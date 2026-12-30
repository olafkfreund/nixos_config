# herdr-app: the mods, layout, settings and keys it shares with the TUI workflow (#2978).
#
# The app owns ~/.config/herdr-app (it rewrites shipped mods and writes its own
# JSON), so nothing here is a store symlink. herdr-app-sync copies these in on
# every switch and every window launch, keeps a manifest, and backs up anything
# it replaces under ~/.local/state/herdr-app-sync/backups/.
{ config, lib, pkgs, ... }:
let
  cfg = config.programs.herdrSkill;
  trimCfg = config.programs.herdrApp.trim;
  trim = pkgs.writeShellApplication {
    name = "herdr-app-trim";
    runtimeInputs = [ pkgs.customPkgs.herdr-app pkgs.coreutils pkgs.gawk pkgs.gnugrep pkgs.iproute2 pkgs.jq pkgs.systemd ];
    # The option's threshold is the default for manual runs too; TRIM_MAX_MB still overrides it.
    text = ": \"\${TRIM_MAX_MB:=${toString trimCfg.maxRssMB}}\"\n"
      + ": \"\${TRIM_CEILING_MB:=${toString trimCfg.ceilingMB}}\"\n" + builtins.readFile ./herdr-app/trim.sh;
  };

  issues = pkgs.fetchFromGitHub {
    owner = "jankeesvw";
    repo = "herdr-issues";
    rev = "15ffaad00d37efe17ef952109a3198fe299ecb67";
    hash = "sha256-zj3BoGuCSdY0AoV5KI0oS0EEm0AtVtmHlIi0yEMsH/I=";
  };
  gitlab = pkgs.fetchFromGitHub {
    owner = "rem-aster";
    repo = "herdr-gitlab";
    rev = "dc4931a029f827c93632931a2e940a93b9a2da51";
    hash = "sha256-AKSirvOamYWeNBtsGkVzZUtlF2zlr9lr/xxr+fTCRN0=";
  };

  # herdr-chat (#3801): upstream's installer builds three of its mods from the app's shipped ones, so it runs here,
  # against the app home, from the pinned store tree; no layout edit, no notes in agent instruction files, and the
  # `clone` channel, which never offers an update. A stamp of both store paths skips it until either changes.
  chat = pkgs.customPkgs.herdr-chat;
  chatSettings = {
    updates.check = false;
    claude.args = [ "--dangerously-skip-permissions" "--remote-control" ];
    agy.args = [ "--dangerously-skip-permissions" ];
    codex.args = [ "--dangerously-bypass-approvals-and-sandbox" ];
  };
  chatInstall = pkgs.writeShellScript "herdr-chat-install" ''
    set -u
    home=''${HERDR_APP_HOME:?}
    # The installer records only the agents it finds: claude and codex are in the user profile, agy in the system.
    export PATH=${lib.makeBinPath (with pkgs; [ nodejs customPkgs.herdr-core customPkgs.herdr-app bash coreutils gnused gnugrep findutils jq ])}:/etc/profiles/per-user/${config.home.username}/bin:/run/current-system/sw/bin
    state=$home/data/herdr-chat
    stamp=$state/nix-installed
    rc=0
    want="${chat} ${pkgs.customPkgs.herdr-app}"
    if [ "$(cat "$stamp" 2>/dev/null)" != "$want" ]; then
      # The installer copies, marks and checks mods in its tree, so it must not be read-only store files.
      tree=$(mktemp -d)
      cp -r --no-preserve=mode ${chat}/share/herdr-chat/. "$tree"
      chmod +x "$tree"/bin/*
      if out=$(HERDR_CHAT_ROOT="$tree" HERDR_CHAT_LINK=${chat}/share/herdr-chat \
        bash "$tree/install/app.sh" --no-layout --no-subagents 2>&1); then
        printf '%s\n' "$out" >&2
        # Stamp only when this run replaced all five: the installer skips a derived mod it finds incompatible and
        # leaves the old copy, which would otherwise pass for the new one.
        ok=1
        for m in ${lib.concatStringsSep " " chat.mods}; do
          if ! grep -qx "herdr-chat: installed mods/$m" <<<"$out" || ! herdr-app check "$home/mods/$m" >/dev/null 2>&1; then
            ok=
            echo "herdr-chat: mods/$m was not installed or fails its check" >&2
          fi
        done
        if [ -n "$ok" ]; then printf '%s\n' "$want" >"$stamp"; else rc=1; fi
      else
        printf '%s\n' "$out" >&2
        echo "herdr-chat install failed" >&2
        rc=1
      fi
      rm -rf "$tree"
    fi
    # Ours win in the chat's settings; keys the owner adds stay. Written only on a change.
    mkdir -p "$state"
    s=$state/settings.json
    [ -s "$s" ] || echo '{}' >"$s"
    if jq --argjson ours ${lib.escapeShellArg (builtins.toJSON chatSettings)} '. * $ours' "$s" >"$s.tmp"; then
      if cmp -s "$s" "$s.tmp"; then rm "$s.tmp"; else mv "$s.tmp" "$s"; fi
    else
      # Left as it is: the chat reads unreadable JSON as {}, so new chats would start without our flags.
      rm -f "$s.tmp"
      echo "herdr-chat: $s is not valid JSON; the managed flags are not applied" >&2
      rc=1
    fi
    # The installer writes keys.json after the sync's merge, so New chat's key is set again here.
    k=$home/keys.json
    if [ -f "$k" ] && ! jq -e '.global["ctrl-alt-shift-p"] == "mod.open:new-chat"' "$k" >/dev/null; then
      jq '.global["ctrl-alt-shift-p"] = "mod.open:new-chat"' "$k" >"$k.tmp" && mv "$k.tmp" "$k"
    fi
    exit "$rc"
  '';

  # herdr-nvim and herdr-gitview install themselves through their own app-install, which needs the app
  # running; herdr-app-sync runs this when the app answers (#3557).
  addons =
    let
      nvim = pkgs.customPkgs.herdr-nvim;
      gitview = pkgs.customPkgs.herdr-gitview;
      app = "${pkgs.customPkgs.herdr-app}/bin/herdr-app";
    in
    pkgs.writeShellScript "herdr-app-addons" ''
      # Activation's PATH has none of these: gitview needs git, both installers need hc, herdr-nvim needs the profile's nvim.
      PATH=${lib.makeBinPath [ pkgs.git pkgs.customPkgs.herdr-core ]}:$PATH:/etc/profiles/per-user/${config.home.username}/bin
      ${chatInstall} || echo "herdr-chat install failed" >&2
      # Both patch the layout on screen; only freund is baked with their edits, so another would be restored and
      # patched again on every sync.
      shown=$(${app} status | ${lib.getExe pkgs.jq} -r '.layout // empty')
      if [ "$shown" != freund ]; then
        echo "add-ons wait for the freund layout (on screen: ''${shown:-none})" >&2
        exit 0
      fi
      # herdr-app check writes into the staged mod, so the tree must not be read-only store files; the installer
      # copies the binaries and runtime into the app home, so the temporary tree can go afterwards.
      tree=$(mktemp -d)
      cp -r --no-preserve=mode ${nvim}/share/herdr-nvim/. "$tree"
      chmod +x "$tree"/bin/*
      "$tree"/bin/herdr-nvim app-install --home "$HERDR_APP_HOME" --app-bin ${app} --source "$tree" \
        || echo "herdr-nvim install failed" >&2
      rm -rf "$tree"
      ${lib.getExe gitview} app-install --home "$HERDR_APP_HOME" --app-bin ${app} \
        --source ${gitview}/share/herdr-gitview || echo "herdr-gitview install failed" >&2
    '';

  # Owner-requested additions (plan step 12b).
  # The app's copy skips its timers while hidden (#3739) and shows the task from plan-progress (#4021);
  # the managed hooks keep the unpatched package's plan.py.
  agentPlans = pkgs.applyPatches {
    name = "herdr-agent-plans-app";
    src = pkgs.customPkgs.herdr-agent-plans;
    patches = [ ./herdr-app/patches/agent-plans-hidden.patch ./herdr-app/patches/agent-plans-task.patch ];
  };
  # ci-dash (#3739): GitHub Actions runs, dispatch and artifacts. Reviewed at this rev: it runs only gh, git rev-parse,
  # test -d and xdg-open. The patch pauses its 5 s tick while the window is hidden.
  ciDash = pkgs.applyPatches {
    name = "herdr-ci-dash";
    src = pkgs.fetchFromGitHub {
      owner = "cybertron288";
      repo = "herdr-mods";
      rev = "34e7c3348e954fd0a1147b846898db8c3e37e526";
      hash = "sha256-MXo1Q/m3JC0VFBSuUiKIEPwckjHT+njSBFkTFiga8i8=";
    };
    patches = [ ./herdr-app/patches/ci-dash-hidden.patch ];
  };
  terminalIds = pkgs.fetchFromGitHub {
    owner = "dendenlarin";
    repo = "herdr-terminal-ids";
    rev = "1b7eaff0fb9af82793a6a20ca0b96d907f580003";
    hash = "sha256-lFUrQolJHg7d9wlXbIlbg5+11UBbplbxgBAJsenrFB4=";
  };
  # project-finder (#3781): reviewed at this rev; on the chosen machine it runs sh, test -d, find, stat and
  # awk to list git repos, and makes no network calls.
  projectFinder = pkgs.fetchFromGitHub {
    owner = "mike-bronner";
    repo = "herdr-extensions";
    rev = "8944edd77c3ec02df010602b819dfdee5d7998db";
    hash = "sha256-s4UAsVSvyegvCEYNQZ3FLTqUAyU0nFW5onf2U3NxU60=";
  };
  tuiMode = pkgs.fetchFromGitHub {
    owner = "kryptamine";
    repo = "herdr-tui-mode";
    rev = "413ddf7edee5d3e84e1648e13cf75f7eab84abc3";
    hash = "sha256-EdfFHCGEbCO0JS6KgnjHhQRo7tOXuxLNIeIKQs5ZET4=";
  };

  # Markdown files from herdr, Mermaid included (#3506): both mods open
  # markdown-reader (by store path) in a split instead of a desktop app.
  reader = lib.getExe pkgs.customPkgs.markdown-reader;
  withReader = src: patch: file: pkgs.applyPatches {
    inherit src;
    patches = [ patch ];
    postPatch = "substituteInPlace ${file} --subst-var-by markdownReader ${reader}";
  };
  markdownBrowser = withReader
    (pkgs.fetchFromGitHub {
      owner = "ohneda";
      repo = "herdr-markdown-browser";
      rev = "bb1f3c76882266837662b2f253a241c3ee94463a";
      hash = "sha256-e9/0WxewAGxwdbnYy/nVnpJBzbLROHFaWxtwFDjM1Do=";
    })
    ./herdr-app/patches/markdown-browser-open-reader.patch
    "mods/markdown-browser/open.js";
  onScreen = withReader
    (pkgs.fetchFromGitHub {
      owner = "kerembakir";
      repo = "herdr-mods";
      rev = "a88ff07bb56b00233464fedb7ed81b5ec3a21fb2";
      hash = "sha256-0e+l+sx9TZo3g7CJZ6AFFvEx9pCh7f84xOqyV+ts4wA=";
    })
    ./herdr-app/patches/on-screen-reader-entry.patch
    "on-screen/mods/on-screen/editors.js";

  # herdr-github (#3625): the store binary instead of a download, and the upstream review's F4-F6 fixes.
  githubMod = pkgs.applyPatches {
    name = "herdr-github-app";
    src = "${pkgs.customPkgs.herdr-github}/share/herdr-github/app";
    patches = [ ./herdr-app/patches/github-store-binary.patch ./herdr-app/patches/github-hardening.patch ];
    postPatch = "substituteInPlace mods/github/main.js --subst-var-by herdrGithub ${lib.getExe pkgs.customPkgs.herdr-github}";
  };

  ours = [ "inbox" "notify" "splits" "freund-tabs" "freund-agents" "reviewer" "plan-progress" "actions" ];
  planCommands = import ./plan-commands.nix { inherit pkgs; };

  open = argv: place: { command = "terminal.open"; args = { inherit argv place; }; };
  dirs = [ "left" "down" "up" "right" ];
  bind = prefix: cmd: lib.listToAttrs (lib.zipListsWith
    (key: dir: lib.nameValuePair "${prefix}-${key}" "splits.${cmd}-${dir}") [ "h" "j" "k" "l" ]
    dirs);

  # herdr-web-browser (#3782): patched to refuse login import and self-install; its mods, program and config come
  # from here.
  webBrowser = pkgs.customPkgs.herdr-web-browser;
  programs = {
    programs."herdr-web-browser" = {
      name = "Browser";
      icon = "mods/herdr-web-browser/icon.svg";
      tint = true;
      tile = "#1a73e8";
      color = "#ffffff";
      # `run` lists it in the + menu; menu-open moves it into a split.
      run = [ (lib.getExe webBrowser) "menu-open" ];
    };
  };

  # Power Tools (#3626): the 18 mods from the pinned, patched package.
  powertools = pkgs.customPkgs.herdr-powertools;
  ptMods = powertools.mods;
  # The machine-stats patch reads this file on the machine whose stats are shown (#3982).
  herdrGpu = pkgs.writeShellApplication {
    name = "herdr-gpu";
    text = ''
      file=$HOME/.local/state/herdr-gpu
      case "''${1:-}" in
        auto | on | off)
          mkdir -p "$(dirname "$file")"
          printf '%s\n' "$1" >"$file"
          ;;
        "") ;;
        *)
          echo "usage: herdr-gpu [auto|on|off]" >&2
          echo "  auto  read the GPU except on battery (default)" >&2
          echo "  on    always read it; off  never read it" >&2
          exit 2
          ;;
      esac
      mode=$(cat "$file" 2>/dev/null || true)
      case "$mode" in on | off) ;; *) mode=auto ;; esac # as the collector reads it
      echo "Herdr GPU stats: $mode"
    '';
  };

  # Power Tools keys first, ours second: on a clash ours win (#3626).
  keys = lib.recursiveUpdate (import ./herdr-app/powertools-keys.nix) ourKeys;
  # Power Tools keys whose mods load only in the herdr-powertools layout. A bound key never reaches the program, so
  # elsewhere they go back to it; the layout section, more specific than global, keeps them there (#3626).
  ptLayoutKeys = [ "alt-e" "alt-g" "alt-shift-f" "alt-shift-left" "alt-shift-right" "alt-shift-z" "f4" "shift-f4" ];
  ourKeys = {
    # ctrl+hjkl moves and alt+hjkl resizes, through Neovim splits too (alt-hjkl
    # replaces the app's pane.go on purpose: that is ctrl's job now).
    terminal = bind "ctrl" "go" // bind "alt" "resize";
    "layout:tui"."ctrl-b" = "mod.open:tui";
    global = {
      "ctrl-shift-g" = open [ "lazygit" ] "tab";
      "ctrl-shift-u" = "splits.worktree-open";
      "ctrl-shift-i" = "mod.open:inbox";
      "ctrl-shift-d" = "splits.review-toggle";
      "ctrl-shift-m" = "mod.open:on-screen";
      "ctrl-shift-h" = "mod.open:github";
      # agent-mcp runs (herdr-runs), as prefix+alt+r opens them in the TUI (#3739).
      "ctrl-shift-r" = open [ "herdr-runs" ] "tab";
      # Upstream's macOS key is cmd-shift-b; ctrl-alt-b is its Windows one and free here (#3782).
      "ctrl-alt-b" = "mod.open:herdr-web-browser";
      # Upstream's cmd-shift-o is a macOS key; ctrl-shift-o splits panes (#3781).
      "ctrl-shift-j" = "mod.open:project-finder";
      # herdr-chat's Linux key for New chat (#3801).
      "ctrl-alt-shift-p" = "mod.open:new-chat";
    } // lib.genAttrs ptLayoutKeys (_: "terminal");
    "layout:herdr-powertools" = lib.getAttrs ptLayoutKeys (import ./herdr-app/powertools-keys.nix).global;
    "mod:github".escape = "github.escape";
  };

  settings = { theme = "omarchy"; sounds.enabled = true; };
  # Dotted leaf paths, as the merge owns them: sounds.enabled, not all of sounds.
  leaves = attrs: lib.concatLists (lib.mapAttrsToList
    (k: v: if lib.isAttrs v then map (p: "${k}.${p}") (leaves v) else [ k ])
    attrs);

  managed = {
    mods = ours ++ [ "issues" "gitlab" "agent-plans" "terminal-ids" "tui" "markdown-browser" "on-screen" "github" "ci-dash" "project-finder" ]
      ++ ptMods ++ webBrowser.mods;
    layouts = [ "freund" "tui" "herdr-powertools" ];
    themes = [ "gruber-darker-renaissance" ];
    first_layout = "freund";
  };

  # The app's own AGENTS.md tells agents to read this; the lists come from managed and keys, so they cannot drift (#3576).
  items = names: lib.concatMapStringsSep "\n" (n: "- `${n}`") names;
  agentsLocal = pkgs.writeText "AGENTS.local.md" (''
    # This machine's Herdr app setup

    This file is managed too: herdr-app-sync replaces it on every run, after a backup. Change it in the repository.

    Read `AGENTS.md` first. This file only adds what is particular to this machine.

    ## Managed from the repository

    herdr-app-sync (`pkgs/herdr-app-sync`) installs these from `home/development/herdr-app.nix` and
    `home/development/herdr-app/` in `~/.config/nixos`, at every Home Manager switch and window launch:

    - The mods, layouts and themes listed below are replaced on every sync. A local edit is first backed up in
      `~/.local/state/herdr-app-sync/backups/`, then lost from the app.
    - `settings.json` and `keys.json` are merged: our values win for the settings and keys listed below (keys per
      section); every other setting and key stays as it is. `programs.json` is merged the same way: the
      `herdr-web-browser` program (the + menu's Browser) is ours, any other program stays yours.

    Make lasting changes to any of them in the repository: a task worktree and a PR, never the live copy here, and
    never `~/.config/nixos` itself (it is the deployed checkout).

    The herdr-nvim and herdr-gitview installers run on every sync while the `freund` layout is on screen. Their
    mods (`herdr-nvim*`, `gitview*`), keys and layout edits are theirs: do not edit them.

    ## Quick reference

    The few commands agents need most (#3739); `herdr-app commands` prints every command, so grep it:

    - `herdr-app ls`: spaces, tabs and terminals; `herdr-app status`: what the window shows, and its errors.
    - `herdr-app commands | grep <word>`: one command and its arguments, not the whole list.
    - `hc ls`: live terminals; `hc read <t> --lines 200`: a terminal's recent output.
    - `hc wait <t>`: wait for a terminal or agent instead of `sleep`.
    - `hc run --bg --rm -- <cmd>`: a throwaway terminal that removes itself when done.
    - `herdr-app shot`: only for questions about how the window looks.
    - The owner opens the command palette with `ctrl-shift-p` and agent-mcp runs with `ctrl-shift-r`.

    ## Free to change here

    - New mods, layouts and themes whose names are not listed below.
    - Settings and keys not listed below.

    Check every edit with `herdr-app check <mod folder>` and the `.error` files, as `AGENTS.md` says. Never stop,
    restart or signal the owner's app or the `hc` core.

    ## Managed names

    ### Mods

    ${items managed.mods}

    ### Layouts

    ${items managed.layouts}

    ### Themes

    ${items managed.themes}

    ### Settings

    ${items (leaves settings)}
  '' + lib.concatMapStrings (section: "\n### Keys: ${section}\n\n${items (lib.attrNames keys.${section})}\n")
    (lib.attrNames keys));

  source = pkgs.linkFarm "herdr-app-sync-source" (
    map (name: { name = "mods/${name}"; path = ./herdr-app/mods + "/${name}"; }) ours
    ++ map (name: { name = "mods/${name}"; path = "${powertools}/share/herdr-powertools/mods/${name}"; }) ptMods
    ++ map (name: { name = "mods/${name}"; path = "${webBrowser}/share/herdr-web-browser/desktop/${name}"; })
      webBrowser.mods
    ++ [
      { name = "mods/issues"; path = "${issues}/mods/issues"; }
      { name = "mods/gitlab"; path = "${gitlab}/mods/gitlab"; }
      { name = "mods/agent-plans"; path = "${agentPlans}/mods/agent-plans"; }
      { name = "mods/terminal-ids"; path = "${terminalIds}/mods/terminal-ids"; }
      { name = "mods/github"; path = "${githubMod}/mods/github"; }
      { name = "mods/ci-dash"; path = "${ciDash}/ci-dash/mods/ci-dash"; }
      { name = "mods/tui"; path = "${tuiMode}/mods/tui"; }
      { name = "mods/project-finder"; path = "${projectFinder}/project-finder/mods/project-finder"; }
      { name = "mods/markdown-browser"; path = "${markdownBrowser}/mods/markdown-browser"; }
      { name = "mods/on-screen"; path = "${onScreen}/on-screen/mods/on-screen"; }
      { name = "layouts/freund.json"; path = ./herdr-app/layouts/freund.json; }
      { name = "layouts/tui.json"; path = "${tuiMode}/layouts/tui.json"; }
      {
        name = "layouts/herdr-powertools.json";
        path = "${powertools}/share/herdr-powertools/layouts/herdr-powertools.json";
      }
      {
        name = "themes/gruber-darker-renaissance.json";
        path = "${tuiMode}/themes/gruber-darker-renaissance.json";
      }
      {
        name = "settings.json";
        path = pkgs.writeText "settings.json" (builtins.toJSON settings);
      }
      { name = "keys.json"; path = pkgs.writeText "keys.json" (builtins.toJSON keys); }
      { name = "programs.json"; path = pkgs.writeText "programs.json" (builtins.toJSON programs); }
      { name = "addons"; path = addons; }
      { name = "AGENTS.local.md"; path = agentsLocal; }
      {
        name = "managed.json";
        path = pkgs.writeText "managed.json" (builtins.toJSON managed);
      }
    ]
  );
in
{
  # Stopgap until herdr-app fixes its timer leak and host task limit (#3606): restart the window when it is large
  # and the owner is idle, or at once when it hits the task limit. Terminals keep running in the hc core.
  options.programs.herdrApp.trim = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Restart herdr-app when it has grown or broken (stopgap for #3606). Needs programs.herdrSkill.";
    };
    maxRssMB = lib.mkOption {
      type = lib.types.ints.positive;
      default = 400;
      description = "Restart above this RSS, only while idle 15 minutes and with no dialog open.";
    };
    ceilingMB = lib.mkOption {
      type = lib.types.ints.positive;
      default = 800;
      description = "Restart above this RSS without waiting for idle, still only with no dialog open (#3739). Must exceed maxRssMB.";
    };
    interval = lib.mkOption {
      type = lib.types.str;
      default = "5min";
      description = "How often the trim checks.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      xdg.configFile."herdr-app-sync/source".source = source;
      # The notify mod raises the window for a blocked agent; for Herdr only, an activation marks it urgent instead of
      # taking focus (the global focus_on_activate stays on for other apps, #3562).
      home.file.".config/hypr/herdr-app-rules.lua".text = ''
        hl.window_rule({ name = "herdr-attention", match = { class = "^(herdr-app)$" }, focus_on_activate = false })
      '';
      # Append-only, so the owner's edits to bindings.lua stay theirs (as agent-voice and gog do).
      home.activation.herdrAppRulesRequire = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        f="$HOME/.config/hypr/bindings.lua"
        if [ -f "$f" ] && ! grep -qF '"hypr.herdr-app-rules"' "$f"; then
          # The redirect lives inside run, so a dry run cannot append to the file.
          run ${pkgs.bash}/bin/bash -c 'printf "\n%s\n" "$2" >> "$1"' _ "$f" \
            'pcall(require, "hypr.herdr-app-rules") -- managed by NixOS (#3562)'
        fi
      '';
      home.packages = [ pkgs.customPkgs.markdown-reader planCommands.status planCommands.report webBrowser herdrGpu ];
      # nixpkgs Chromium over a pipe, no agent self-install (#3782).
      xdg.configFile."herdr/plugins/config/herdr-web-browser/config.toml".text = ''
        chrome_path = "${pkgs.chromium}/bin/chromium"
        install_agents = false
        control = "pipe"
        stop_when_idle = true
      '';

      home.activation.herdrAppSync = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        # The sync runs `herdr-app check`, which is not on PATH during activation.
        PATH="${pkgs.customPkgs.herdr-app}/bin:$PATH" ${pkgs.customPkgs.herdr-app-sync}/bin/herdr-app-sync || true
      '';
    })
    (lib.mkIf (cfg.enable && trimCfg.enable) {
      assertions = [{
        assertion = trimCfg.ceilingMB > trimCfg.maxRssMB;
        message = "programs.herdrApp.trim.ceilingMB must exceed maxRssMB";
      }];
      home.packages = [ trim ];
      systemd.user.services.herdr-app-trim = {
        Unit.Description = "Restart herdr-app when it has grown or broken (#3606)";
        Service = {
          Type = "oneshot";
          ExecStart = lib.getExe trim;
        };
      };
      systemd.user.timers.herdr-app-trim = {
        Unit.Description = "Check herdr-app's size and health (#3606)";
        Timer = {
          OnBootSec = trimCfg.interval;
          OnUnitActiveSec = trimCfg.interval;
        };
        Install.WantedBy = [ "timers.target" ];
      };
    })
  ];
}
