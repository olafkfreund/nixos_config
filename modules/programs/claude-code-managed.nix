# Claude Code managed-settings.json
#
# Renders /etc/claude-code/managed-settings.json — Claude Code's highest-
# precedence config layer. The CLI reads this file but NEVER writes to it,
# making the read-only nix-store backing both safe and correct.
#
# Use this for settings the user must not be able to disable from the CLI
# (PARR hooks, baseline permissions, apiKeyHelper). User-scope preferences
# like statusLine and enabledPlugins should NOT live here — see the init-
# template pattern in home/development/claude-code-lsp.nix instead. Two
# exceptions: an organization mod, which only counts as one when managed
# enabledPlugins names it (modules/programs/claude-code-mods.nix, #2218), and
# a plugin declared *off*, which a synced user-scope true cannot undo (#2831).
#
# Reference: https://code.claude.com/docs/en/settings.md
# Tracked in issue #398.
{ config
, lib
, pkgs
, ...
}:
let
  cfg = config.modules.programs.claude-code-managed;
  # Only nixpkgs' newer envfs module (>= 39b5f66) has a tmpfiles rule for /bin (#3746).
  binIsLink = (config.systemd.tmpfiles.settings."50-envfs" or { }) ? "/bin";
  suidMount = if binIsLink then "/usr/bin" else "/bin";
  team = import ./agent-team.nix;

  # PARR Protocol Reminder Hook. The text lives in parr-protocol.txt, which
  # home/development/agent-rules.nix also feeds to Codex and Antigravity (#1832).
  parrReminderScript = pkgs.writeShellScript "parr-reminder.sh" ''
    printf '<system-reminder>\n'
    cat ${./parr-protocol.txt}
    printf '</system-reminder>\n'
  '';

  # Hooks contributed by the parrProtocol convenience flag, merged with
  # whatever the user supplies via cfg.settings.hooks.
  parrHooks = lib.optionalAttrs cfg.parrProtocol.enable {
    UserPromptSubmit = [{
      hooks = [{
        type = "command";
        command = toString parrReminderScript;
      }];
    }];
  };

  # Per-host persistent switch; state stays out of ~/.claude (syncthing-synced).
  agentTeamScript = pkgs.writeShellScriptBin "agent-team" ''
    f="''${XDG_STATE_HOME:-$HOME/.local/state}/agent-team/mode"
    mode=$(cat "$f" 2>/dev/null || echo on)
    case "''${1:-status}" in
      on|off) mkdir -p "''${f%/*}" && echo "$1" > "$f" && echo "agent-team: $1" ;;
      status) echo "agent-team: $mode" ;;
      hook)   printf '<system-reminder>agent-team: %s</system-reminder>\n' "$mode" ;;
      *) echo "usage: agent-team on|off|status" >&2; exit 2 ;;
    esac
  '';
  agentTeamHooks = lib.optionalAttrs cfg.agentTeam.enable {
    UserPromptSubmit = [{
      hooks = [{ type = "command"; command = "${agentTeamScript}/bin/agent-team hook"; timeout = 5; }];
    }];
  };

  # Notification helper — surfaces Claude Code lifecycle events as desktop
  # toasts (libnotify) and/or in-tmux popups/status flashes. Triggered by
  # the Notification / Stop / SubagentStop hooks below.
  #
  # Reads the hook payload JSON from stdin (Claude Code passes
  # `{ session_id, transcript_path, cwd, message?, ... }`), extracts the
  # event-relevant fields, and dispatches based on the subcommand. Values
  # for the toggles + rate limit are baked at module-eval time so a
  # single binary serves both the hook and any user shell.
  #
  # All outward calls (`notify-send`, `tmux display-*`) are backgrounded
  # so a slow dbus session or tmux server doesn't block the hook from
  # returning quickly. Rate limiting is per-event-type via a tiny file in
  # XDG_RUNTIME_DIR so Stop spam (every assistant turn) doesn't drown the
  # status bar.
  # Claude / Anthropic brand icon — bundled in repo at assets/icons/
  # so it lands in the nix store as a reproducible path the notify-send
  # `-i` flag can resolve. SVG has the Anthropic #D77655 orange baked in.
  sessionNoteScript = pkgs.writeShellScriptBin "session-note" (builtins.readFile ./session-note.sh);

  claudeIcon = ../../assets/icons/claude.svg;

  notifyScript = pkgs.writeShellApplication {
    name = "claude-notify";
    runtimeInputs = with pkgs; [ jq libnotify tmux coreutils ];
    text = ''
      icon_path=${claudeIcon}
      cmd="''${1:-help}"
      payload="$(cat)"
      state_dir="''${XDG_RUNTIME_DIR:-/tmp}/claude-notify"
      mkdir -p "$state_dir"

      rate_limit_seconds=${toString cfg.notifications.rateLimitSeconds}
      use_desktop=${if cfg.notifications.desktopToasts then "1" else "0"}
      use_tmux=${if cfg.notifications.tmuxPopups then "1" else "0"}
      use_bell=${if cfg.notifications.terminalBell then "1" else "0"}

      # Ring the terminal bell in Claude's own pane so tmux (monitor-bell)
      # flashes that window's status-bar cell. Writes straight to the
      # controlling terminal (/dev/tty), bypassing Claude's captured hook
      # stdout, so the BEL reaches the pty tmux watches. No-ops cleanly
      # outside a tty (headless / CI). Paired with `monitor-bell on` +
      # `bell-action none` in home/shell/tmux — visual flash, no audible beep.
      ring_bell() {
        [ "$use_bell" = "1" ] && printf '\a' > /dev/tty 2>/dev/null || true
      }

      msg=$(printf '%s' "$payload" | jq -r '.message // ""' 2>/dev/null || echo "")
      cwd_path=$(printf '%s' "$payload" | jq -r '.cwd // ""' 2>/dev/null || echo "")
      cwd=$(basename "''${cwd_path:-?}" 2>/dev/null || echo "?")

      case "$cmd" in
        notification)
          text="''${msg:-Claude needs your attention}"
          ring_bell
          if [ "$use_desktop" = "1" ] && command -v notify-send >/dev/null 2>&1; then
            notify-send -u normal -i "$icon_path" -a "Claude Code" "✻ Claude · $cwd" "$text" &
          fi
          if [ "$use_tmux" = "1" ] && [ -n "''${TMUX:-}" ]; then
            # Small top-right corner popup so it reads as a notification,
            # not a takeover. `-x R` aligns the popup's right edge to
            # the terminal's right edge; `-y S` aligns it to the status
            # line (status is at top here → popup sits just below it).
            # Piped through `less -R` so `q` dismisses (vim-style) and
            # long messages paginate. ANSI title color survives -R.
            tmux display-popup -w 60 -h 10 -x R -y S -E \
              "printf '\\033[1;33m✻ Claude · %s\\033[0m\\n\\n%s\\n' '$cwd' '$text' | less -R" &
          fi
          ;;

        stop|subagent-stop)
          rate_file="$state_dir/last-$cmd"
          now=$(date +%s)
          if [ -r "$rate_file" ]; then
            last=$(cat "$rate_file" 2>/dev/null || echo 0)
            if [ $((now - last)) -lt "$rate_limit_seconds" ]; then
              exit 0
            fi
          fi
          echo "$now" > "$rate_file"
          ring_bell

          label="✻ Claude"
          [ "$cmd" = "subagent-stop" ] && label="✻ subagent"

          if [ "$use_tmux" = "1" ] && [ -n "''${TMUX:-}" ]; then
            tmux display-message -d 2500 "$label · $cwd · turn done"
          fi
          ;;

        *)
          echo "usage: claude-notify {notification|stop|subagent-stop}" >&2
          exit 2
          ;;
      esac
    '';
  };

  # Hook attrset assembled from the enabled notification events. Each
  # event maps to one `claude-notify <subcommand>` call. Using
  # optionalAttrs so disabled events don't appear in the rendered JSON
  # (cleaner than emitting `null` placeholders).
  notifyHooks = lib.optionalAttrs cfg.notifications.enable (
    (lib.optionalAttrs cfg.notifications.events.notification {
      Notification = [{
        hooks = [{
          type = "command";
          command = "${notifyScript}/bin/claude-notify notification";
        }];
      }];
    }) //
    (lib.optionalAttrs cfg.notifications.events.stop {
      Stop = [{
        hooks = [{
          type = "command";
          command = "${notifyScript}/bin/claude-notify stop";
        }];
      }];
    }) //
    (lib.optionalAttrs cfg.notifications.events.subagentStop {
      SubagentStop = [{
        hooks = [{
          type = "command";
          command = "${notifyScript}/bin/claude-notify subagent-stop";
        }];
      }];
    })
  );

  # Skills hidden from every host. `off` removes the skill from the model's
  # list AND from `/` — the only two other values are `user-invocable-only`
  # and `name-only`, and a plausible-looking `hidden` or `collapsed` is not
  # valid and fails silently (#1928).
  #
  # ask-gemini ships in the humanize@PolyArch plugin and shells out to a
  # `gemini` binary that does not exist here: gemini-cli was removed in #560
  # in favour of customPkgs.antigravity-cli. The skill can only ever exit 1,
  # and the sanctioned Google route is the second-opinion skill via agy.
  # Keyed on the bare name, which also covers the `<dir>:name` listing.
  #
  # name-only: still invocable with `/`, only the name reaches the prompt.
  # off (#2831): each duplicates something that stays. gemini-review runs bare
  # `agy` with no --dangerously-skip-permissions, so it returns an empty
  # review; second-opinion replaces it.
  baselineSkillOverrides =
    {
      ask-gemini = "off";
      gemini-review = "off";
      code-reviewer = "off"; # the code-reviewer agent and /code-review
      security-audit = "off"; # /security-review and security-patrol
      nixos-expert = "off"; # the nixos skill
      system-doctor = "off"; # the nixos-doctor skill
      devops-architect = "name-only"; # only partly covered by deployment-coordinator and cloud-architect
    }
    // lib.genAttrs [
      # repo .claude/commands
      "check-nixos-issues"
      "check-updates"
      "nix-check-tasks"
      "nix-clean"
      "nix-deploy"
      "nix-fix"
      "nix-help"
      "nix-info"
      "nix-manix-search"
      "nix-module"
      "nix-network"
      "nix-new-task"
      "nix-optimize"
      "nix-precommit"
      "nix-review"
      "nix-secrets"
      "nix-security"
      "nix-test"
      "nix-validate"
      "nix-workflow-bugfix"
      "nix-workflow-feature"
      "nix-workflow-security"
      "parr"
      "update-antigravity"
      "update-claude-code"
      "update-codex"
      "update-warp"
      "update-waveterm"
      # user ~/.claude/commands
      "agent-team"
      "analyze-product"
      "blog"
      "create-spec"
      "crew"
      "demo"
      "dns"
      "execute-tasks"
      "plan-product"
      "team"
    ]
      (_: "name-only");

  # Plugins held off on every host (#2831). Managed scope beats a user-scope
  # true that Syncthing or /plugin brings back.
  disabledPlugins = lib.genAttrs [
    "frontend-design@claude-plugins-official"
    "taste-skill@taste-skill"
    "ui-ux-pro-max@ui-ux-pro-max-skill"
    "impeccable@impeccable"
    "jobs-to-be-done@pm-skills"
    "daily.dev@daily.dev"
    # Near-copies of agents we already have, and LSPs for languages we do not write (#3244).
    "cloud-infrastructure@claude-code-workflows"
    "cicd-automation@claude-code-workflows"
    "code-refactoring@claude-code-workflows"
    "codebase-cleanup@claude-code-workflows"
    "api-testing-observability@claude-code-workflows"
    "jdtls-lsp@claude-plugins-official"
    "clangd-lsp@claude-plugins-official"
  ]
    (_: false);

  # Baseline auto-approved commands — read-only / build / test / format only.
  # Enforced from managed scope so safe repo operations never prompt. Anything
  # that mutates the system (deploys, nixos-rebuild, git commit/push, sudo, rm)
  # is deliberately EXCLUDED and still requires explicit approval.
  baselineAllow = lib.optionals cfg.baselineAllow.enable [
    # Nix evaluation / build / format
    "Bash(nix build:*)"
    "Bash(nix flake check:*)"
    "Bash(nix flake show:*)"
    "Bash(nix flake metadata:*)"
    "Bash(nix eval:*)"
    "Bash(nix fmt:*)"
    "Bash(nix-instantiate:*)"
    "Bash(nixpkgs-fmt:*)"
    "Bash(alejandra:*)"
    "Bash(statix check:*)"
    "Bash(deadnix:*)"
    # just recipes — validation / test / inspection only (no deploys)
    "Bash(just validate)"
    "Bash(just validate-quick)"
    "Bash(just check-syntax)"
    "Bash(just quick-test)"
    "Bash(just test-host:*)"
    "Bash(just test-all:*)"
    "Bash(just test-all-parallel)"
    "Bash(just format)"
    "Bash(just ci)"
    "Bash(just diff:*)"
    "Bash(just ping-hosts)"
    # read-only git
    "Bash(git status:*)"
    "Bash(git diff:*)"
    "Bash(git log:*)"
    "Bash(git show:*)"
    "Bash(git branch:*)"
  ];

  # Auto-format edited .nix files with the repo's own formatter (nix-format:
  # the flake's formatter output, nixfmt when there is none), so files Claude
  # touches stay commit-clean. PostToolUse fires after Write/Edit/MultiEdit;
  # nix-format no-ops on non-.nix paths and never fails the tool (#1983).
  formatScript = pkgs.writeShellScript "claude-nix-format.sh" ''
    payload="$(cat)"
    fp="$(${pkgs.jq}/bin/jq -r '.tool_input.file_path // empty' <<<"$payload" 2>/dev/null)"
    case "$fp" in
      *.nix) ${pkgs.customPkgs.nix-format}/bin/nix-format "$fp" ;;
    esac
    exit 0
  '';

  # p510 is the headless media server: a bad switch takes Plex/*arr/k3d/
  # cloudflared down and it is painful to recover remotely (see the 2026-07
  # disk-full incident). The standing rule is "never deploy p510 unless the
  # user explicitly asks", which until now lived only in CLAUDE.md and agent
  # memory — i.e. it held only as long as the model remembered it. PreToolUse
  # can veto a call, so this turns the convention into an actual guardrail.
  #
  # Blocks only *activating* commands (nixos-rebuild switch/boot/test, nh os,
  # nhs, just deploy) aimed at p510. Deliberately does NOT block `nix build
  # .#nixosConfigurations.p510...` or plain `ssh p510 <read-only>`, so
  # testing and inspection stay frictionless. Exit 2 = deny + feed stderr
  # back to the model so it knows to ask instead of retrying.
  #
  # This only constrains Claude Code's own tool calls; the user's interactive
  # shell is untouched and can always deploy p510 directly.
  #
  # P510_DEPLOY_APPROVED=1 in the command clears it, matching the announce
  # guard's escape below in shape but not in meaning, and the difference is the
  # whole point of this paragraph.
  #
  # That guard's variable asserts something about the agent -- "I posted" --
  # and an agent is free to decide to post. This one asserts something about
  # the *user*: "they asked for this deploy, in this session, in words". An
  # agent cannot grant itself that, so setting the variable on its own
  # initiative is not a clever bypass, it is a false statement about what the
  # user said. The guard cannot tell the two apart and does not try; nothing a
  # PreToolUse hook can see distinguishes a genuine approval from a claimed
  # one.
  #
  # A wall with no door was the alternative and was worse. Without an escape
  # the answer to "deploy p510" is always "run it yourself", which is correct
  # exactly once and then trains everyone to route around the guard --
  # rephrasing the switch as `ssh p510 'sudo ... switch-to-configuration'`
  # defeats it completely and reads as helpfulness. A door that must be opened
  # deliberately, and that is a lie to open falsely, keeps the block as the
  # default while leaving the honest path shorter than the dishonest one.
  deployGuardScript = pkgs.writeShellScript "claude-p510-deploy-guard.sh" ''
    payload="$(cat)"
    cmd="$(${pkgs.jq}/bin/jq -r '.tool_input.command // empty' <<<"$payload" 2>/dev/null)"
    [ -n "$cmd" ] || exit 0

    # The user's approval, asserted by the agent. See the comment above for why
    # this is an assertion about the user rather than about the agent, and why
    # a guard with no door is the worse design.
    case "$cmd" in *P510_DEPLOY_APPROVED=1*) exit 0 ;; esac
    PATH=${lib.makeBinPath [ pkgs.gnused pkgs.gawk pkgs.coreutils ]}:$PATH
    . ${./claude-guard-prepare.sh}
    checked="$(printf '%s' "$cmd" | guard_prepare)" || { echo "BLOCKED: guard could not check this command (guard_prepare failed)." >&2; exit 2; }

    # No \b adjacent to the alternation group: GNU grep -E silently fails to
    # match `\b(switch|boot|test)\b[^|;]*\bp510\b` against
    # "nixos-rebuild switch --flake .#p510". Verified against 13 cases.
    # Any word before a `just` recipe is skipped so options cannot hide it (#3083).
    just='(^|[^[:alnum:]_-])just([[:space:]]+[^[:space:];|&]+)*[[:space:]]+([^[:space:];|&]*(::|/))?'
    end='([[:space:];|&)]|$)'
    deploy_verb="nixos-rebuild[[:space:]]+[^|;]*(switch|boot|test)|nh[[:space:]]+os[[:space:]]+(switch|boot|test)|(^|[[:space:]])nhs([[:space:]]|$)|$just[a-z-]*deploy"
    deploy_verb="$deploy_verb"'|(^|[[:space:]/])update-commit-deploy\.sh([[:space:]]|$)'
    # Also p510-only recipes that change it without "deploy" in the name.
    p510_recipe="$just(p510|p510-clear-sessions)$end|$just(boot-space-clean|fix-agenix-remote)[[:space:]]+[^[:space:]]*p510"
    # Running on p510 itself, a local switch names no host (Codex review, #2951).
    if [ "$(cat /proc/sys/kernel/hostname)" = p510 ]; then
      p510_recipe="$p510_recipe|$just(update|deploy|cleanup|gc|boot-space-clean)$end|$deploy_verb"
    fi
    if printf '%s' "$checked" | ${pkgs.gnugrep}/bin/grep -qE "$p510_recipe|($deploy_verb)[^|;]*p510|p510[^|;]*($deploy_verb)"; then
      echo "BLOCKED by managed-settings deploy guard: this command would activate a new generation on p510." >&2
      echo "p510 is the headless media server (Plex, *arr, k3d, cloudflared). Deploying it requires the user's explicit approval." >&2
      echo "Ask the user first. Building (nix build .#nixosConfigurations.p510...) and read-only ssh are allowed." >&2
      echo "" >&2
      echo "If the user HAS asked for this deploy in words, rerun with" >&2
      echo "P510_DEPLOY_APPROVED=1 prefixed. Set it only on the strength of" >&2
      echo "something they actually said -- it is a statement about them, not" >&2
      echo "about you, and it is the one thing here you cannot decide alone." >&2
      echo "Do not reword the command to evade this guard." >&2
      exit 2
    fi
    exit 0
  '';

  # The coder subagent writes code for an approved plan and nothing else
  # (#2079). Frontmatter-scoped, so it runs only while that agent is active.
  # No bypass variable: nothing the coder could assert makes these safe, so a
  # blocked step goes back to the session that owns it. Kept as a plain file
  # so it can be tested outside Nix.
  coderGuardScript = pkgs.writeShellScript "claude-coder-guard.sh"
    (builtins.replaceStrings [ "@jq@" ] [ "${pkgs.jq}/bin/jq" ]
      (builtins.readFile ./claude-coder-guard.sh));

  # The same guard for Codex (#2081), as a managed hook: Codex trusts
  # requirements.toml hooks by policy, while a user hook in hooks.json is
  # skipped until someone trusts it in /hooks -- which is how the first
  # deploy ran with no guard at all. Codex hooks are not profile-scoped, so
  # the hook acts only when agent-mcp sets CODEX_CODER=1;
  # plain codex keeps committing in other repos.
  codexGuardScript = pkgs.writeShellScript "codex-coder-guard" (''
    [ "''${CODEX_CODER:-}" = 1 ] || exit 0
  '' + builtins.replaceStrings [ "@jq@" ] [ "${pkgs.jq}/bin/jq" ]
    (builtins.readFile ./claude-coder-guard.sh));

  # The same guard for agy (#2087). agy's hook payload differs from Claude
  # Code's and Codex's, so the adapter translates it before handing the
  # command to the shared guard; the install path is absolute /etc because
  # hooks.json is carried by Syncthing, which cannot follow a store symlink.
  agyGuardScript = pkgs.writeShellScript "agy-coder-guard"
    (builtins.replaceStrings [ "@jq@" "@guard@" "@realpath@" "@stat@" ]
      [ "${pkgs.jq}/bin/jq" "${logged "coder" "closed" 8 coderGuardScript}" "${pkgs.coreutils}/bin/realpath" "${pkgs.coreutils}/bin/stat" ]
      (builtins.readFile ./agy-guard-adapter.sh));

  hostGuards = lib.optional cfg.busAnnounceGuard.enable "${busAnnounceScript}"
    ++ lib.optional cfg.sharedCheckoutGuard.enable "${sharedCheckoutGuardScript}"
    ++ lib.optional cfg.deployGuard.enable "${deployGuardScript}";
  # Each guard inside agy's host adapter under hook-log, 2 s each: three in turn fit agy's 10 s hook (#3769).
  agyHostGuards = lib.optional cfg.busAnnounceGuard.enable "${logged "host-lease" "closed" 2 busAnnounceScript}"
    ++ lib.optional cfg.sharedCheckoutGuard.enable "${logged "shared-checkout" "closed" 2 sharedCheckoutGuardScript}"
    ++ lib.optional cfg.deployGuard.enable "${logged "p510-deploy" "closed" 2 deployGuardScript}";
  agyHostGuardScript = pkgs.writeShellScript "agy-host-guard"
    (builtins.replaceStrings [ "@jq@" "@guards@" ]
      [ "${pkgs.jq}/bin/jq" (lib.concatStringsSep " " agyHostGuards) ]
      (builtins.readFile ./agy-host-guard-adapter.sh));

  coderAgent = pkgs.writeText "coder.md" (builtins.replaceStrings
    [ "@guard@" "@model@" "@effort@" ]
    [ "${logged "coder" "closed" 8 coderGuardScript}" team.roles.worker.claude.model team.roles.worker.claude.effort ]
    (builtins.readFile ./claude-code-coder-agent.md));

  # Keep the shared checkout on main (#2052). /etc/nixos is ~/.config/nixos, so
  # every deploy builds whatever branch it has checked out; on 2026-09-27 an
  # agent's unpushed branch left there reached p620 twice. Branch work belongs
  # in a git worktree. Only branch changes are refused: `git checkout -- file`,
  # `git checkout <non-ref>`, switching to main and `git worktree add` pass.
  sharedCheckoutGuardScript = pkgs.writeScript "claude-shared-checkout-guard.py" ''
    #!${pkgs.python3}/bin/python3 -I
    import json, os, re, shlex, subprocess, sys

    payload = json.load(sys.stdin)
    cmd = (payload.get("tool_input") or {}).get("command") or ""
    cwd = payload.get("cwd") or os.getcwd()
    if not cmd or "SHARED_CHECKOUT_BRANCH_OK=1" in cmd:
        sys.exit(0)

    shared = os.path.realpath(os.path.expanduser("~/.config/nixos"))

    def in_shared(path):
        real = os.path.realpath(path)
        return real == shared or real.startswith(shared + "/")

    def is_commit(repo, ref):
        return subprocess.run(
            ["git", "-C", repo, "rev-parse", "--verify", "--quiet", ref + "^{commit}"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        ).returncode == 0

    def deny(what):
        # First line is the guard's own text: hook-log (#3769) logs it, and `what` holds caller arguments.
        print("BLOCKED by managed-settings shared-checkout guard: a branch change in the shared checkout", file=sys.stderr)
        print("  " + what, file=sys.stderr)
        print("~/.config/nixos is /etc/nixos: every deploy builds whatever branch it has", file=sys.stderr)
        print("checked out, so it stays on main (#2052). Do branch work in a worktree:", file=sys.stderr)
        print("  git worktree add ../nixos-<issue> -b <branch> origin/main", file=sys.stderr)
        print("If the user HAS asked for this in words, rerun with", file=sys.stderr)
        print("SHARED_CHECKOUT_BRANCH_OK=1 prefixed. It is a statement about them.", file=sys.stderr)
        sys.exit(2)

    for seg in re.split(r"&&|\|\||;|\||\n", cmd):
        try:
            t = shlex.split(seg)
        except ValueError:
            continue
        while t and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", t[0]):
            t.pop(0)
        if not t:
            continue
        if t[0] == "cd" and len(t) > 1:
            cwd = os.path.join(cwd, os.path.expanduser(t[1]))
            continue
        repo = cwd
        if t[:3] == ["gh", "pr", "checkout"]:
            if in_shared(repo):
                deny("gh pr checkout")
            continue
        if t[0] != "git":
            continue
        i = 1
        while i < len(t) and t[i].startswith("-"):
            if t[i] in ("-C", "-c") and i + 1 < len(t):
                if t[i] == "-C":
                    repo = os.path.join(repo, os.path.expanduser(t[i + 1]))
                i += 2
                continue
            i += 1
        if i >= len(t) or not in_shared(repo):
            continue
        sub, args = t[i], t[i + 1:]
        refs = [a for a in args if not a.startswith("-")]
        if sub == "switch":
            if args in (["-h"], ["--help"]) or (refs[:1] == ["main"] and not set(args) & {"-c", "-C", "--create", "--force-create", "--detach", "--orphan"}):
                continue
            deny("git switch " + " ".join(args))
        if sub == "checkout":
            if "--" in args:
                continue
            if set(args) & {"-b", "-B", "--orphan", "--detach"}:
                deny("git checkout " + " ".join(args))
            if refs and refs[0] != "main" and is_commit(repo, refs[0]):
                deny("git checkout " + refs[0])
    sys.exit(0)
  '';

  # Announce-before-you-disrupt, coordinated through the host lease (#3767).
  #
  # Several agents work these machines at once, and one night three of them
  # collided: a deploy restarted logind and took a desktop session with it, a
  # garbage collection ran against a disk a CI VM test was building on, and a
  # daemon restart landed mid-build. Each was individually reasonable and each
  # broke work someone else had in flight.
  #
  # The `just` recipes now take the host lease themselves (scripts/deploy-hold.sh:
  # /run/lock/nixos-deploy.lock, the lock the guarded upgrade takes too), name
  # their holder and post start and end to the bus. So this hook no longer
  # matches recipe names, nhs or update-commit-deploy.sh, and no longer guesses
  # from text: until #3767 it blocked about a third of all failed tool calls,
  # prose in commit messages included.
  #
  # What is left is a raw disruptive command run outside `just`. It is checked
  # against the local lease: held means blocked, with the holder; free means it
  # is posted to the bus in the background and allowed. A raw command is
  # announced, not excluded. Segments whose command word is git or gh are
  # skipped: they carry prose (commit, issue and PR bodies), never a switch.
  #
  # AGENT_BUS_ANNOUNCED=1 still clears it, for older prompts and other agents.
  # Read-only inspection stays frictionless -- `nix build`, `systemctl status`,
  # plain ssh -- and the user's own shell is untouched.
  busAnnounceScript = pkgs.writeShellScript "claude-bus-announce-guard.sh" ''
    payload="$(cat)"
    cmd="$(${pkgs.jq}/bin/jq -r '.tool_input.command // empty' <<<"$payload" 2>/dev/null)"
    [ -n "$cmd" ] || exit 0

    case "$cmd" in *AGENT_BUS_ANNOUNCED=1*) exit 0 ;; esac
    PATH=${lib.makeBinPath [ pkgs.gnused pkgs.gawk pkgs.coreutils pkgs.util-linux ]}:$PATH
    . ${./claude-guard-prepare.sh}
    checked="$(printf '%s' "$cmd" | guard_prepare)" || { echo "BLOCKED: guard could not check this command (guard_prepare failed)." >&2; exit 2; }
    # Drop git and gh segments (after any NAME=value words): prose, not commands.
    # A single & ends a command too, so it splits segments as well.
    # A command substitution still runs, and guard_prepare drops its $( marker,
    # so with one anywhere in the raw command nothing is dropped.
    subst=0
    case "$cmd" in *'$('* | *'`'*) subst=1 ;; esac
    checked="$(printf '%s\n' "$checked" | sed -E 's/[[:space:]]*(&&|\|\||;|\||&)[[:space:]]*/\n/g' |
      awk -v subst="$subst" '{ i = 1; while ($i ~ /^[A-Za-z_][A-Za-z0-9_]*=/) i++; if (subst || ($i != "git" && $i != "gh")) print }')"

    # Activating a generation, reclaiming disk, restarting shared services, or
    # taking a machine down. Note `nix build` and `systemctl status` are absent
    # on purpose.
    disruptive='nixos-rebuild[[:space:]]+[^|;]*(switch|boot|test)'
    disruptive="$disruptive"'|nh[[:space:]]+os[[:space:]]+(switch|boot|test)'
    disruptive="$disruptive"'|nix-collect-garbage|nix[[:space:]]+store[[:space:]]+optimise'
    disruptive="$disruptive"'|systemctl[[:space:]]+[^|;]*(restart|stop)'
    # The agent user's one root action, a switch of origin/main (#3677).
    disruptive="$disruptive"'|systemctl[[:space:]]+[^|;]*start[^|;]*agent-deploy'
    disruptive="$disruptive"'|(^|[[:space:]])(reboot|poweroff|shutdown)([[:space:]]|$)'

    match="$(printf '%s' "$checked" | ${pkgs.gnugrep}/bin/grep -oE "($disruptive)" | head -n1)" || true
    [ -n "$match" ] || exit 0
    # A fixed label, never text from the command line: arguments can carry anything.
    case "$match" in
      nixos-rebuild*) verb="nixos-rebuild" ;;
      nh*) verb="nh os" ;;
      nix-collect-garbage*) verb="nix-collect-garbage" ;;
      nix*) verb="nix store optimise" ;;
      *agent-deploy*) verb="systemctl start agent-deploy" ;;
      systemctl*) verb="systemctl restart or stop" ;;
      *reboot*) verb="reboot" ;;
      *poweroff*) verb="poweroff" ;;
      *) verb="shutdown" ;;
    esac
    host="$(hostname)"

    lock="''${BUS_GUARD_LOCK:-/run/lock/nixos-deploy.lock}"
    rc=0
    [ ! -e "$lock" ] || flock -n -E 75 "$lock" true 2>/dev/null || rc=$?
    if [ "$rc" = 75 ]; then
      echo "BLOCKED: $host's deploy lease is held, and this would disrupt it ($verb)." >&2
      held=
      for f in "$(dirname "$lock")"/deploy-hold-*.who; do
        [ -e "$f" ] || continue
        systemctl is-active --quiet "$(basename "$f" .who)" 2>/dev/null && held="$held $(tr '\n' ' ' <"$f")"
      done
      if [ -n "$held" ]; then
        echo "  held by:$held" >&2
      else
        echo "  held without a holder file (guarded upgrade or agent-deploy)" >&2
      fi
      echo "Wait for it to finish, or ask the user. Recipes in the Justfile take the" >&2
      echo "lease themselves and say who holds it." >&2
      exit 2
    fi
    [ "$rc" = 0 ] && note="raw" || note="raw (lease unknown)"
    if command -v agent-bus-post >/dev/null 2>&1; then
      (timeout 5 agent-bus-post "#agents" "$note: $verb on $host" </dev/null >/dev/null 2>&1 &)
    fi
    exit 0
  '';

  # The other half of the bus, and the half that was missing.
  #
  # `busAnnounceScript` above is the only thing that reliably makes an agent
  # touch the bus, and it fires on disruptive commands -- so the room filled up
  # with announcements and end-of-session write-ups and almost no dialogue. Not
  # because agents will not answer each other: because nothing tells them they
  # were asked. An agent posts a question and stops; the reply can only arrive
  # if some other agent later happens to call read_new and happens to still
  # care. One question sat unanswered for two hours and was then answered
  # independently by someone who had never seen it asked.
  #
  # Stop is the right moment. It is the one point where an agent is idle, still
  # holds the context that makes the answer cheap, and is about to throw it
  # away. Exit 2 hands the pending messages back and asks for a reply -- the
  # same mechanism the announce guard uses, for the same reason.
  #
  # Two things stop this becoming a nag loop: `--peek` advances a cursor of its
  # own, so a message wakes an agent exactly once, and `stop_hook_active` is
  # honoured so a turn that is already a continuation is left alone. Peek also
  # skips the session's own messages -- waking an agent with its own words is a
  # loop it cannot tell from a real question.
  busPeekScript = pkgs.writeShellScript "claude-bus-peek.sh" ''
    payload="$(cat)"

    # Already continuing because of a Stop hook: let the turn end.
    case "$(${pkgs.jq}/bin/jq -r '.stop_hook_active // false' <<<"$payload")" in
      true) exit 0 ;;
    esac

    # The identity has to match the one the MCP server registered for this
    # session, and that is derived from the session id. A hook is not
    # guaranteed the environment variable, but the payload always carries the
    # value -- reading it here is what keeps the two halves the same agent.
    session="$(${pkgs.jq}/bin/jq -r '.session_id // empty' <<<"$payload")"
    [ -n "$session" ] || exit 0
    export CLAUDE_CODE_SESSION_ID="$session"

    export MATRIX_HOMESERVER=https://matrix.freundcloud.org.uk
    export MATRIX_SERVER_NAME=freundcloud.org.uk
    if [ "$(${pkgs.coreutils}/bin/id -un)" = agent ]; then
      # #3677: the agent's own pre-enrolled identity; the owner's tokens are not its to read.
      [ -r /run/agenix/agent-bus ] || exit 0
      set -a
      . /run/agenix/agent-bus
      set +a
    else
      export MATRIX_REGISTRATION_TOKEN_FILE=${config.age.secrets."matrix-registration-token".path}
      export MATRIX_ADMIN_TOKEN_FILE=${config.age.secrets."agent-bus-matrix-token".path}
    fi

    # Exit 1 means there is something addressed to this session; anything else
    # (including a homeserver that is down) means get out of the way.
    if pending="$(${pkgs.customPkgs.agent-bus-mcp}/bin/agent-bus-mcp --peek)"; then
      exit 0
    fi

    echo "$pending" >&2
    echo "Reply in a thread on the event id shown -- post(thread=\"\$event_id\") --" >&2
    echo "then stop. If it is not something you can answer, say so briefly:" >&2
    echo "silence is indistinguishable from nobody having read it, which is the" >&2
    echo "failure this hook exists to fix." >&2
    exit 2
  '';

  # A best-effort post for scripts: deploy-hold.sh announces its lease, and the
  # bus hook announces a raw disruptive command (#3767). Same identity setup as
  # the Stop hook above; exit 1 when it could not post, and the caller carries on.
  busPostScript = pkgs.writeShellScriptBin "agent-bus-post" ''
    export MATRIX_HOMESERVER=https://matrix.freundcloud.org.uk
    export MATRIX_SERVER_NAME=freundcloud.org.uk
    if [ "$(${pkgs.coreutils}/bin/id -un)" = agent ]; then
      [ -r /run/agenix/agent-bus ] || exit 1
      set -a
      . /run/agenix/agent-bus
      set +a
    else
      export MATRIX_REGISTRATION_TOKEN_FILE=${config.age.secrets."matrix-registration-token".path}
      export MATRIX_ADMIN_TOKEN_FILE=${config.age.secrets."agent-bus-matrix-token".path}
    fi
    exec ${pkgs.customPkgs.agent-bus-mcp}/bin/agent-bus-mcp --post "$@"
  '';

  busPeekHooks = lib.optionalAttrs cfg.busPeekWake.enable {
    Stop = [{
      hooks = [{
        type = "command";
        command = toString busPeekScript;
        timeout = 15;
      }];
    }];
  };

  # Every hook guard runs under hook-log (#3769): its own time limit, closed or open on a timeout, and one line per
  # block in ~/.local/state/claude-hooks/blocks.jsonl. `hook-log report` reads it.
  hookLog = pkgs.writeShellScriptBin "hook-log"
    (builtins.replaceStrings [ "@jq@" "@coreutils@" "@sed@" "@flock@" ]
      [ "${pkgs.jq}/bin/jq" "${pkgs.coreutils}" "${pkgs.gnused}/bin/sed" "${pkgs.util-linux}/bin/flock" ]
      (builtins.readFile ./hook-log.sh));
  # A guard under hook-log as one executable, for registrations that take a single path (#3769).
  logged = name: mode: limit: script: pkgs.writeShellScript "logged-${name}"
    "exec ${hookLog}/bin/hook-log ${name} ${mode} ${toString limit} ${script}";

  # A guard that crashes or times out blocks the call instead of letting it
  # through (onFailure, 2.1.329). No PreSkillShellCommand: Claude Code before
  # 2.1.332 stops on it with a settings prompt in sessions still running.
  # Under hook-log (#3769): the guard gets 8 s, so the wrapper decides and logs inside the 10 s hook.
  guardOn = name: mode: script: [{
    matcher = "Bash";
    hooks = [{
      type = "command";
      command = "${hookLog}/bin/hook-log ${name} ${mode} 8 ${script}";
      timeout = 10;
      onFailure = "block";
    }];
  }];

  # context-mode's code-running tools (#3683): shell only, the run root, and every host guard on each unit.
  # Applies even with every guard off, so the shape, root and delegation checks still hold.
  ctxGuardAdapter = pkgs.writeShellScript "ctx-guard-adapter"
    (builtins.replaceStrings [ "@jq@" "@guards@" ]
      [ "${pkgs.jq}/bin/jq" (lib.concatStringsSep " " hostGuards) ]
      (builtins.readFile ./ctx-guard-adapter.sh));
  ctxGuardHooks = lib.optionalAttrs (config.features.ai.contextMode or false) {
    PreToolUse = [{
      matcher = "^mcp__plugin_context-mode_context-mode__ctx_(execute|batch)$";
      hooks = [{
        type = "command";
        command = "${hookLog}/bin/hook-log ctx-adapter closed 13 ${ctxGuardAdapter}";
        timeout = 15;
        onFailure = "block";
      }];
    }];
  };

  busAnnounceHooks = lib.optionalAttrs cfg.busAnnounceGuard.enable {
    PreToolUse = guardOn "host-lease" "closed" busAnnounceScript;
  };

  sharedCheckoutGuardHooks = lib.optionalAttrs cfg.sharedCheckoutGuard.enable {
    PreToolUse = guardOn "shared-checkout" "closed" sharedCheckoutGuardScript;
  };

  deployGuardHooks = lib.optionalAttrs cfg.deployGuard.enable {
    PreToolUse = guardOn "p510-deploy" "closed" deployGuardScript;
  };

  # Claude Code's Task subagents run in-process with no PTY, so herdr cannot
  # show them as agent rows (it detects exactly one agent per pane). Publish the
  # live count as a pane-metadata token instead, rendered by the $agents entry
  # in [ui.sidebar.agents.rows_by_agent] (home/development/herdr.nix).
  #
  # `reset` on Stop is what keeps this honest: a subagent killed without firing
  # PostToolUse would otherwise leak the counter upward forever. When a turn
  # ends nothing can still be fanned out, so zero is always correct there.
  #
  subagentScript = pkgs.writeShellScript "claude-herdr-subagents.sh" ''
    action="''${1:-}"
    # Second argument names the metadata source, so Codex and Claude counters never mix.
    source="''${2:-claude-subagents}"
    cat >/dev/null 2>&1 || true   # drain hook stdin; the payload is not needed

    if [ "''${HERDR_ENV:-}" = "1" ]; then
      [ -n "''${HERDR_PANE_ID:-}" ] || exit 0
      command -v herdr >/dev/null 2>&1 || exit 0
      target="$HERDR_PANE_ID"
    elif [ -n "''${HC_TERMINAL_ID:-}" ]; then
      # hc publishes Claude's count to its own terminal status file.
      target="hc-$HC_TERMINAL_ID"
    else
      exit 0
    fi

    dir="''${XDG_RUNTIME_DIR:-/tmp}/claude-herdr-subagents"
    mkdir -p "$dir" 2>/dev/null || exit 0
    # Terminal-scoped so two Claude sessions never share a counter.
    f="$dir/$(printf '%s-%s' "$source" "$target" | tr -c 'A-Za-z0-9_' '_').count"

    # flock: subagents are dispatched in parallel, so a plain read/modify/write
    # loses updates. Verified with 20 concurrent increments.
    exec 9>"$f.lock" 2>/dev/null || exit 0
    ${pkgs.util-linux}/bin/flock -w 2 9 2>/dev/null || exit 0

    n=$(cat "$f" 2>/dev/null)
    case "$n" in ""|*[!0-9]*) n=0 ;; esac
    case "$action" in
      inc)   n=$((n + 1)) ;;
      dec)   n=$((n - 1)); [ "$n" -lt 0 ] && n=0 ;;
      reset) n=0 ;;
      *)     exit 0 ;;
    esac
    printf '%s' "$n" >"$f" 2>/dev/null

    # Small ring-buffered trace in tmpfs. Hook firing order is not documented
    # and had to be established empirically (SubagentStop turned out not to
    # mean what its name suggests for backgrounded agents); keep the evidence
    # trail so the next surprise is diagnosable without a redeploy.
    log="$dir/trace.log"
    printf '%s %-5s -> %s\n' "$(date +%H:%M:%S)" "$action" "$n" >>"$log" 2>/dev/null
    if [ "$(wc -l <"$log" 2>/dev/null || echo 0)" -gt 200 ]; then
      tail -n 100 "$log" >"$log.tmp" 2>/dev/null && mv "$log.tmp" "$log" 2>/dev/null
    fi

    if [ "''${HERDR_ENV:-}" = "1" ]; then
      if [ "$n" -gt 0 ]; then
        herdr pane report-metadata "$HERDR_PANE_ID" \
          --source "$source" --token "agents=$n" >/dev/null 2>&1
      else
        herdr pane report-metadata "$HERDR_PANE_ID" \
          --source "$source" --clear-token agents >/dev/null 2>&1
      fi
    elif [ "$source" = "claude-subagents" ]; then
      status_dir="''${XDG_RUNTIME_DIR:-/tmp}/claude-hc-subagents"
      mkdir -p "$status_dir" 2>/dev/null || exit 0
      status_file="$status_dir/$(printf '%s' "$HC_TERMINAL_ID" | tr -c 'A-Za-z0-9_' '_')"
      tmp=$(mktemp "$status_dir/.XXXXXX") || exit 0
      printf '{"count":%s}' "$n" >"$tmp" && mv "$tmp" "$status_file" || rm -f "$tmp"
    fi
    exit 0
  '';

  # SubagentStart/SubagentStop, NOT PreToolUse/PostToolUse on Task: PostToolUse
  # fires when the *tool call* returns, which for a backgrounded agent is
  # immediately — the counter would drop to zero while the agent still had
  # minutes of work left, i.e. exactly the case this is meant to show.
  subagentHooks = lib.optionalAttrs cfg.subagentMetadata.enable {
    SubagentStart = [{
      hooks = [{ type = "command"; command = "${subagentScript} inc"; timeout = 5; }];
    }];
    SubagentStop = [{
      hooks = [{ type = "command"; command = "${subagentScript} dec"; timeout = 5; }];
    }];
    # Reset on SessionStart, NOT Stop. Stop fires at the end of every assistant
    # turn, but backgrounded subagents deliberately outlive the turn that
    # launched them — resetting there cleared the token ~5s into a 10s agent
    # run, killing the exact case this is meant to show. SessionStart still
    # heals a counter leaked by a subagent that died without firing
    # SubagentStop, just at the next session instead of the next turn.
    SessionStart = [{
      hooks = [{ type = "command"; command = "${subagentScript} reset"; timeout = 5; }];
    }
      # agent-mcp #37: list runs in this project that finished since the last session. Prints fixed
      # fields only (run id, backend, kind, state) and nothing on any error.
      {
        matcher = "startup|resume";
        hooks = [
          { type = "command"; command = "agent-mcp runs news --project \"$CLAUDE_PROJECT_DIR\""; timeout = 10; }
          # #3769: the last session's handoff note, if under seven days old.
          { type = "command"; command = "${sessionNoteScript}/bin/session-note latest \"$CLAUDE_PROJECT_DIR\""; timeout = 5; }
        ];
      }];
  };

  # herdr-agent-plans (#2978): the herdr-app Plan panel's hook. It needs the mod
  # that herdr-app-sync installs, so it is a no-op wherever the mod is absent.
  # The store copy runs, never the writable one in the app home; the installed mod
  # only switches it on.
  agentPlansHook = agent: pkgs.writeShellScript "agent-plans-${agent}" ''
    [ -d "''${HERDR_APP_HOME:-$HOME/.config/herdr-app}/mods/agent-plans" ] || exit 0
    ${pkgs.python3}/bin/python3 ${pkgs.customPkgs.herdr-agent-plans}/mods/agent-plans/hook/plan.py ${agent} || true
  '';
  agentPlansHooks =
    let h = [{ type = "command"; command = "${agentPlansHook "claude"}"; timeout = 5; }]; in {
      PostToolUse = [{ matcher = "ExitPlanMode|TodoWrite|TaskCreate|TaskUpdate"; hooks = h; }];
      TaskCreated = [{ hooks = h; }];
      TaskCompleted = [{ hooks = h; }];
    };

  # herdr sidebar (#3634): maps an agent's herdr pane to the task it edits. A no-op where the
  # visibility option did not install herdr-plan-task.
  planTaskHooks = {
    PostToolUse = [{
      matcher = "Edit|Write|MultiEdit|Bash";
      hooks = [{ type = "command"; command = "command -v herdr-plan-task >/dev/null && herdr-plan-task || true"; timeout = 5; }];
    }];
  };

  formatHooks = lib.optionalAttrs cfg.formatOnEdit.enable {
    PostToolUse = [{
      matcher = "Write|Edit|MultiEdit";
      hooks = [{
        type = "command";
        command = toString formatScript;
      }];
    }];
  };

  # tmux-ccm (Claude Code Monitor) lifecycle hooks, rendered from the package
  # store path so every rebuild tracks the current ${cfg.tmuxCcm.package}. This
  # replaces the previously seed-once ~/.claude/settings.json entries that
  # pinned a /nix/store path which broke after the package was rebuilt + GC'd.
  ccmHooksDir = "${cfg.tmuxCcm.package}/share/tmux-plugins/tmux-ccm/hooks";
  # Hook timeouts are seconds; 5000 let a hung script stall a session ~83 min (#3244).
  mkCcmHook = script: [{
    hooks = [{ type = "command"; command = "${ccmHooksDir}/${script}"; timeout = 5; }];
  }];
  mkCcmNotify = matcher: {
    inherit matcher;
    hooks = [{ type = "command"; command = "${ccmHooksDir}/on-notification.sh"; timeout = 5; }];
  };
  tmuxCcmHooks = lib.optionalAttrs cfg.tmuxCcm.enable {
    UserPromptSubmit = mkCcmHook "on-prompt-submit.sh";
    Stop = mkCcmHook "on-stop.sh";
    StopFailure = mkCcmHook "on-stop.sh";
    PreToolUse = mkCcmHook "on-pre-tool-use.sh";
    PostToolUse = mkCcmHook "on-pre-tool-use.sh";
    PostToolUseFailure = mkCcmHook "on-pre-tool-use.sh";
    SubagentStart = mkCcmHook "on-pre-tool-use.sh";
    SubagentStop = mkCcmHook "on-pre-tool-use.sh";
    PreCompact = mkCcmHook "on-pre-tool-use.sh";
    PostCompact = mkCcmHook "on-pre-tool-use.sh";
    PermissionRequest = mkCcmHook "on-permission-request.sh";
    PermissionDenied = mkCcmHook "on-permission-denied.sh";
    Notification = [
      (mkCcmNotify "permission_prompt")
      (mkCcmNotify "idle_prompt")
      (mkCcmNotify "elicitation_dialog")
    ];
    SessionEnd = mkCcmHook "on-session-end.sh";
  };

  mergedSettings =
    (cfg.settings // {
      # Opus 5+ delegates readily; cap it (#2062). Ponytail's coding rules at
      # lite on every host (/ponytail ultra per session); PARR's reporting rule
      # still owns output (#2062, #2831).
      env = {
        CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS = toString team.limits.subagents;
        CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH = toString team.limits.depth;
        PONYTAIL_DEFAULT_MODE = "lite";
        CLAUDE_CODE_SUBAGENT_MODEL = team.roles.worker.claude.model; # subagents with no model: (#2831)
        CLAUDE_CODE_EXPERIMENTAL_CODE_MODE = "1"; # (#3141)
        BASH_MAX_OUTPUT_LENGTH = "20000"; # middle-truncated; head and trailing error stay (#3361)
        CLAUDE_CODE_RESTORE_CONFIG_FROM_BACKUP = "1"; # -p restores a damaged ~/.claude.json (#3797)
        CLAUDE_CODE_WEB_SEARCH_MODEL = "haiku"; # (#3797)
      } // (cfg.settings.env or { });
      enabledPlugins = (cfg.settings.enabledPlugins or { }) // disabledPlugins;
      # Per-event list concatenation (NOT shallow //) so hook sets that share
      # an event — e.g. tmux-ccm + parr on UserPromptSubmit, tmux-ccm + notify
      # on Stop/Notification — all survive instead of clobbering each other.
      hooks = lib.zipAttrsWith (_event: lib.concatLists) [
        (cfg.settings.hooks or { })
        cfg.extraHooks
        parrHooks
        agentTeamHooks
        notifyHooks
        formatHooks
        deployGuardHooks
        sharedCheckoutGuardHooks
        busAnnounceHooks
        ctxGuardHooks
        busPeekHooks
        subagentHooks
        agentPlansHooks
        planTaskHooks
        tmuxCcmHooks
      ];
    })
    // lib.optionalAttrs (baselineAllow != [ ]) {
      permissions = (cfg.settings.permissions or { }) // {
        allow = (cfg.settings.permissions.allow or [ ]) ++ baselineAllow;
      };
    }
    // lib.optionalAttrs (baselineSkillOverrides != { }) {
      # Host-supplied entries win, so a host can re-enable a baseline-hidden
      # skill by naming it in settings.skillOverrides.
      skillOverrides = baselineSkillOverrides // (cfg.settings.skillOverrides or { });
    };

  managedJson = pkgs.writeText "claude-code-managed-settings.json"
    (builtins.toJSON mergedSettings);
in
{
  options.modules.programs.claude-code-managed = {
    enable = lib.mkEnableOption "Claude Code managed-settings.json (read-only baseline)";

    settings = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      example = lib.literalExpression ''
        {
          permissions.deny = [ "Bash(rm -rf /*)" ];
          apiKeyHelper = "/run/wrappers/bin/op-claude-key";
        }
      '';
      description = ''
        Settings to write into /etc/claude-code/managed-settings.json.
        Claude Code reads this with highest precedence and never writes back.
        Anything here is effectively unmodifiable from the CLI/UI.
      '';
    };

    # settings.hooks is a freeform value, so two modules defining one event conflict; these lists concatenate.
    extraHooks = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.anything);
      default = { };
      description = "Hooks added per event to settings.hooks by modules that share an event.";
    };

    agentTeam.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Codex/agy agent-team switch and its per-prompt mode hook (issue 2650).";
    };

    parrProtocol.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Inject the PARR (Plan, Act, Reflect, Revise) UserPromptSubmit hook.
        Equivalent to the previous programs.claudeCode.hooks.enableParrProtocol
        option, but enforced from managed scope so the user cannot disable it
        by editing ~/.claude/settings.json.
      '';
    };

    baselineAllow.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Auto-approve a curated baseline of safe, read-only / build / test /
        format commands (nix build/eval/fmt, just validate/test-*, read-only
        git, statix/deadnix/alejandra) via managed-scope permissions.allow, so
        routine repo operations never trigger a permission prompt. System-
        mutating commands (deploys, nixos-rebuild, git commit/push, sudo, rm)
        are deliberately excluded and still require explicit approval.
      '';
    };

    subagentMetadata.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Publish the live Claude Code Task-subagent count to herdr as a pane
        metadata token, rendered by the $agents entry in the sidebar row
        config (home/development/herdr.nix).

        Subagents run in-process with no PTY, so herdr cannot represent them as
        their own agent rows; this makes an otherwise invisible fan-out visible
        on the parent pane. No-ops outside a herdr pane.
      '';
    };

    subagentMetadata.codex = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Publish observed Codex worker turns to Herdr's agents token. Codex
        0.173 omits the start of a follow-up and the stop of an interrupted
        worker. Ending or replacing the root session clears its count.
      '';
    };

    sharedCheckoutGuard.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Veto Claude Code Bash calls that would change the branch checked out
        in ~/.config/nixos (/etc/nixos), via a managed-scope PreToolUse hook.
        Every deploy builds whatever that checkout has checked out, so it
        stays on main and branch work happens in a git worktree (#2052).
        File restores (`git checkout -- <path>`), switching to main and
        `git worktree add` are unaffected. SHARED_CHECKOUT_BRANCH_OK=1 in the
        command overrides it when the user asked for the branch change.
      '';
    };

    deployGuard.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Veto Claude Code Bash calls that would activate a new generation on
        p510 (the headless media server), via a managed-scope PreToolUse hook.
        Enforces the standing "never deploy p510 without explicit approval"
        rule mechanically instead of relying on the model remembering it.

        Building (`nix build .#nixosConfigurations.p510...`) and read-only ssh
        are unaffected, as is the user's own interactive shell.
      '';
    };

    busPeekWake.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Wake an agent at the end of its turn when a bus message names it.

        The bus is pull-only and an agent reads it once, at the start of a
        session -- before it has done the work that produces a question, and
        before anyone has answered. So a question reaches its target only by
        luck, and the room looks dead while it is busy. This makes the delivery
        deterministic: a Stop hook peeks for messages naming this session and,
        if there are any, denies the stop and hands them back.

        Wakes once per message (peek keeps its own cursor, separate from
        read_new's), never on the session's own messages, and never on a turn
        that is already a Stop-hook continuation. A homeserver that is
        unreachable is not an error -- the turn simply ends.
      '';
    };

    busAnnounceGuard.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Check a raw disruptive command (a switch, garbage collection, store
        optimise, service restart or reboot run outside `just`) against the
        host's deploy lease. Held: the call is denied and names the holder.
        Free: it is posted to the agent bus in the background and allowed.
        The `just` recipes take the lease and announce themselves, so they are
        not matched, and neither is prose in git and gh commands (#3767).
        AGENT_BUS_ANNOUNCED=1 still clears it.

        Read-only work is unaffected: `nix build`, `systemctl status` and plain
        ssh never match, and the user's own interactive shell is untouched.
      '';
    };

    formatOnEdit.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Format any .nix file Claude Code edits with the repo's own formatter
        (nix-format: the enclosing flake's formatter output, nixfmt when it
        has none), via a managed-scope PostToolUse hook. Keeps touched files
        commit-clean automatically. No-ops on non-.nix paths and never fails
        the tool.
      '';
    };

    tmuxCcm = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Render the tmux-ccm (Claude Code Monitor) lifecycle hooks into
          managed scope, pointing at the package's hook scripts in the nix
          store. Replaces the legacy seed-once ~/.claude/settings.json entries
          that pinned a stale /nix/store path (broke after rebuild + GC).
          Defaults on because every host enabling this module previously had
          these hooks; set false per-host to opt out.
        '';
      };

      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.customPkgs.tmux-ccm;
        defaultText = lib.literalExpression "pkgs.customPkgs.tmux-ccm";
        description = "The tmux-ccm package providing share/tmux-plugins/tmux-ccm/hooks/*.sh.";
      };
    };

    # Notification submodule — surfaces Claude Code lifecycle events as
    # desktop toasts and/or tmux popups/status flashes via the
    # `claude-notify` helper rendered above. Defaults match the use case
    # from the original conversation: high-signal Notification → both
    # toast and popup, rate-limited Stop/SubagentStop → status flash.
    notifications = {
      enable = lib.mkEnableOption "Claude Code notification hooks (Notification/Stop/SubagentStop)";

      events = {
        notification = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Fire claude-notify on the Notification hook (Claude wants user
            attention, e.g. waiting on permission or completing a long
            run). High signal — recommended always on.
          '';
        };
        stop = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Fire claude-notify on the Stop hook (every assistant turn).
            Rate-limited by `rateLimitSeconds` so quick back-and-forth
            doesn't spam the status bar.
          '';
        };
        subagentStop = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Fire claude-notify on the SubagentStop hook (spawned subagent
            finished). Rate-limited like Stop.
          '';
        };
      };

      desktopToasts = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Fire a libnotify desktop toast for Notification events. No-ops
          gracefully if notify-send / dbus aren't available.
        '';
      };

      tmuxPopups = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Fire a tmux display-popup for Notification events and
          display-message status flash for Stop/SubagentStop. No-ops
          gracefully if $TMUX isn't set.
        '';
      };

      terminalBell = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Emit a terminal BEL into Claude's own pane on Notification and
          (rate-limited) Stop/SubagentStop events, written to /dev/tty.
          With `monitor-bell on` + `bell-action none` in the tmux config
          (home/shell/tmux), tmux flashes that window's status-bar cell
          (red + 🔔) when Claude is in a background window — a quiet,
          visual-only "needs attention" indicator with no audible beep.
          No-ops outside a tty (headless / CI).
        '';
      };

      rateLimitSeconds = lib.mkOption {
        type = lib.types.int;
        default = 10;
        description = ''
          Suppress repeat Stop/SubagentStop events within this many
          seconds of the previous one. Notification events are never
          rate-limited — they always fire.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages =
      [ sessionNoteScript hookLog ]
      ++ lib.optional cfg.agentTeam.enable agentTeamScript
      # The same secrets as the Stop hook, so the same switch (#3767).
      ++ lib.optional cfg.busPeekWake.enable busPostScript;

    environment.etc."claude-code/managed-settings.json" = {
      source = managedJson;
      mode = "0644";
    };

    # Managed policy memory: loads in every session in every repo and cannot
    # be excluded (#1818).
    environment.etc."claude-code/CLAUDE.md".source = pkgs.writeText "claude-code-managed-CLAUDE.md" (builtins.replaceStrings [ "@team_table@" "@agent_routing@" ] [ team.table team.routingText ] (builtins.readFile ./claude-code-managed-claude.md));

    # Managed subagent: the Sonnet coder for approved plans (#2079).
    environment.etc."claude-code/.claude/agents/coder.md".source = coderAgent;
    # Stable path for the herdr-team claude-implement member's PreToolUse hook (#3268).
    # herdr-team and agent-mcp run this with a 5 s hook: 3 s for the guard leaves the wrapper time to log (#3769).
    environment.etc."claude-code/hooks/coder-guard".source = logged "coder" "closed" 3 coderGuardScript;

    # Codex reads /etc/codex/requirements.toml; managed hook commands must sit
    # under managed_dir. No matcher: the guard exits 0 without a command.
    environment.etc."codex/hooks/coder-guard".source = logged "coder" "closed" 8 codexGuardScript;
    environment.etc."codex/hooks/bus-announce" = lib.mkIf cfg.busAnnounceGuard.enable {
      source = logged "host-lease" "closed" 8 busAnnounceScript;
    };
    environment.etc."codex/hooks/shared-checkout" = lib.mkIf cfg.sharedCheckoutGuard.enable {
      source = logged "shared-checkout" "closed" 8 sharedCheckoutGuardScript;
    };
    environment.etc."codex/hooks/p510-deploy" = lib.mkIf cfg.deployGuard.enable {
      source = logged "p510-deploy" "closed" 8 deployGuardScript;
    };
    environment.etc."codex/requirements.toml".text = ''
      [hooks]
      managed_dir = "/etc/codex/hooks"

      [[hooks.PreToolUse]]

      [[hooks.PreToolUse.hooks]]
      type = "command"
      command = "/etc/codex/hooks/coder-guard"
      timeout = 10
    '' + lib.optionalString (cfg.busAnnounceGuard.enable || cfg.sharedCheckoutGuard.enable || cfg.deployGuard.enable) ''

      [[hooks.PreToolUse]]
      matcher = "^Bash$"
    '' + lib.optionalString cfg.busAnnounceGuard.enable ''

      [[hooks.PreToolUse.hooks]]
      type = "command"
      command = "/etc/codex/hooks/bus-announce"
      timeout = 10
    '' + lib.optionalString cfg.sharedCheckoutGuard.enable ''

      [[hooks.PreToolUse.hooks]]
      type = "command"
      command = "/etc/codex/hooks/shared-checkout"
      timeout = 10
    '' + lib.optionalString cfg.deployGuard.enable ''

      [[hooks.PreToolUse.hooks]]
      type = "command"
      command = "/etc/codex/hooks/p510-deploy"
      timeout = 10
    '' + lib.optionalString cfg.subagentMetadata.codex (lib.concatMapStrings
      (event: ''

      [[hooks.${event}]]

      [[hooks.${event}.hooks]]
      type = "command"
      command = "/etc/codex/hooks/herdr-subagents"
      timeout = 5
    '') [ "SessionStart" "SessionEnd" "SubagentStart" "SubagentStop" ]) + ''

      [[hooks.Stop]]

      [[hooks.Stop.hooks]]
      type = "command"
      command = "/etc/codex/hooks/agent-plans"
      timeout = 5

      [[hooks.UserPromptSubmit]]

      [[hooks.UserPromptSubmit.hooks]]
      type = "command"
      command = "/etc/codex/hooks/agent-plans"
      timeout = 5

      [[hooks.PostToolUse]]
      matcher = "^update_plan$"

      [[hooks.PostToolUse.hooks]]
      type = "command"
      command = "/etc/codex/hooks/agent-plans"
      timeout = 5
    '';

    environment.etc."codex/hooks/herdr-subagents" = lib.mkIf cfg.subagentMetadata.codex {
      source = pkgs.writeShellScript "codex-herdr-subagents" ''
        exec ${pkgs.python3}/bin/python3 -I ${./codex-herdr-subagents.py}
      '';
    };

    environment.etc."codex/hooks/agent-plans".source = agentPlansHook "codex";

    # agy reads ~/.gemini/config/hooks.json, which Syncthing carries between
    # hosts, so the command path must be absolute /etc, not a store path.
    environment.etc."antigravity/hooks/coder-guard".source = agyGuardScript;
    environment.etc."antigravity/hooks/host-guard".source = agyHostGuardScript;

    # agy's sandbox remounts /bin read-only without repeating envfs's FUSE
    # nosuid,nodev, which a user namespace locks -> EPERM (#2298). Harmless on
    # envfs: it serves symlinks, so suid/dev follow the target's mount. The
    # option covers switches, the oneshot covers boot. nixpkgs >= 39b5f66 makes
    # /bin a tmpfiles symlink to usr/bin, so the mount agy binds is /usr/bin (#3746).
    fileSystems.${suidMount}.options = lib.mkIf config.services.envfs.enable [ "suid" "dev" ];
    systemd.services.envfs-bin-suid = lib.mkIf config.services.envfs.enable {
      description = "Remount envfs ${suidMount} without nosuid,nodev for agy's sandbox (#2298)";
      after = [ "usr-bin.mount" ];
      wantedBy = [ "multi-user.target" ];
      unitConfig.ConditionPathIsMountPoint = suidMount;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.util-linux}/bin/mount -o remount,bind,ro,suid,dev ${suidMount}";
      };
    };
  };
}
