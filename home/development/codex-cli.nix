{ config, lib, pkgs, osConfig ? null, ... }:
let
  bin = "${config.home.profileDirectory}/bin";
  # Activations call the package by store path, never a profile wrapper; the owner passes the guard for
  # that one command (#3677).
  codexPath = "${config.programs.codex-cli.package}/bin/codex";
  codexRun = lib.optionalString (config.home.username != "agent") "env AGENT_GUARD_OWNER=1 AGENT_GUARD_VIA=activation " + codexPath;
  dev = config.features.development;
  # The same gate as claude-code-mcp.nix, which installs the wrapper.
  mcpCfg = if osConfig == null then { } else osConfig.features.ai.mcp or { };
  contextMode = osConfig != null && (osConfig.features.ai.contextMode or false); # #3683
  obsidianActive = (mcpCfg.enable or false) && (mcpCfg.obsidian.enable or false) && (config.features.desktop.obsidian or false);
  hookCmd = "${config.home.homeDirectory}/.local/bin/codex-nix-format";
  team = import ../../modules/programs/agent-team.nix;

  # Appended after a profile's root keys (#3263).
  agentsTable = ''

    [agents]
    max_threads = ${toString team.limits.subagents}
    max_depth = ${toString team.limits.depth}
  '';

  # Codex PostToolUse hook: format every .nix file an edit touched with
  # nix-format (#1983). apply_patch hands over patch text, not paths, so the
  # paths come from its "*** Add File:/Update File:/Move to:" headers; every
  # string in tool_input is scanned because the field layout is undocumented.
  codexNixFormat = pkgs.writeShellScript "codex-nix-format" ''
    payload="$(cat)"
    cwd="$(${pkgs.jq}/bin/jq -r '.cwd // empty' <<<"$payload" 2>/dev/null)"
    ${pkgs.jq}/bin/jq -r '(.tool_input.file_path // empty | "*** Update File: \(.)"),
                          ([.tool_input | .. | strings] | .[])' <<<"$payload" 2>/dev/null \
      | ${pkgs.gnused}/bin/sed -nE 's/^\*\*\* (Add File|Update File|Move to): (.*\.nix)$/\2/p' \
      | while IFS= read -r f; do
          case "$f" in /*) ;; *) f="''${cwd:-$PWD}/$f" ;; esac
          ${pkgs.customPkgs.nix-format}/bin/nix-format "$f"
        done
    exit 0
  '';

in
{
  imports = [ ./codex-cli/module.nix ];

  programs.codex-cli = {
    enable = true;

    # `codex` is the real binary name (pkgs.codex, see overlays/custom-packages.nix). The rest are
    # convenience aliases so existing muscle memory keeps working.
    shellAliases = {
      ai-code = "codex";
      openai-codex = "codex";
      cx = "codex";
      code-ai = "codex";
      codex-project = "codex-project";
      cx-project = "codex-project";
      cx-analyze = "codex-project analyze";
      cx-ask = "codex-project ask";
      codex-manager = "codex -p manager";
    };
  };

  # Complementary dev tooling that pairs well with AI-assisted coding.
  # Codex owns ~/.codex/config.toml; activation edits its root keys in place.
  home.packages = lib.optional contextMode pkgs.customPkgs.context-mode ++ (with pkgs; [
    prettier
    eslint
    python313Packages.black # Python formatter (pin py3.13 to match languages.nix/nvim.nix; bare `black` is py3.14 now and collides in home-manager-path)
    httpie # User-friendly HTTP client
    mcp-language-server # bridges nixd-agent to Codex as MCP tools (#1983)
  ]);

  # Stable path, so the hooks.json entry and Codex's trust hash survive rebuilds.
  home.file.".local/bin/codex-nix-format".source = codexNixFormat;

  home.file.".codex/manager.config.toml".text = ''
    # codex-manager profile (#3263).
    model = "${team.roles.manager.codex.model}"
    model_reasoning_effort = "${team.roles.manager.codex.effort}"
    review_model = "${team.roles.reviewer.codex.model}"
  '' + agentsTable;

  home.file.".codex/review.config.toml".text = ''
    # codex -p review profile: the reviewer role (#3264).
    model = "${team.roles.reviewer.codex.model}"
    model_reasoning_effort = "${team.roles.reviewer.codex.effort}"
  '' + agentsTable;

  # Never `exit` in an activation entry: they are concatenated into one script.
  home.activation = {
    codexNixdMcp = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [ -x "${codexPath}" ] && ! ${codexRun} mcp get nixd >/dev/null 2>&1; then
        $DRY_RUN_CMD ${codexRun} mcp add nixd -- \
          "${bin}/mcp-language-server" --workspace . --lsp "${bin}/nixd-agent"
      fi
    '';

    # After codexNixdMcp, so the two never edit config.toml at once (#3316).
    codexAgentMcp = lib.mkIf (dev.enable && dev.agentMcp) (lib.hm.dag.entryAfter [ "codexNixdMcp" ] ''
      if [ -x "${codexPath}" ]; then
        # The helper runs bare `codex`: this user's own CLI, not the agent-as wrapper on the profile (#3677).
        # A function, not a package: the closure check refuses any other bin/codex. The subshell scopes it.
        (codex() { ${codexRun} "$@"; }; export -f codex
        PATH="${bin}:${lib.makeBinPath [ pkgs.jq pkgs.python3 ]}:$PATH" DRY_RUN_CMD="$DRY_RUN_CMD" \
          ${pkgs.bash}/bin/bash ${./codex-agent-mcp.sh} "$HOME/.codex/config.toml" "${bin}/agent-mcp")
      fi
    '');

    # context-mode, search tools only: registered when on, our table removed when off (#3683).
    codexContextMode = lib.hm.dag.entryAfter [ "codexNixdMcp" "codexAgentMcp" ] ''
      PATH="${lib.makeBinPath [ pkgs.python3 ]}:$PATH" DRY_RUN_CMD="$DRY_RUN_CMD" \
        ${pkgs.bash}/bin/bash ${./codex-context-mode.sh} "$HOME/.codex/config.toml" \
        "${bin}/context-mode-mcp" ${if contextMode then "on" else "off"}
    '';

    # After both, for the same reason. A stale command (an old store path) is replaced (#3425).
    codexObsidianMcp = lib.mkIf obsidianActive (lib.hm.dag.entryAfter [ "codexNixdMcp" "codexAgentMcp" ] ''
      if [ -x "${codexPath}" ]; then
        cur=$(${codexRun} mcp get obsidian-rest --json 2>/dev/null | ${pkgs.jq}/bin/jq -r '.transport.command // empty' || true)
        if [ -n "$cur" ] && [ "$cur" != "${bin}/obsidian-rest-mcp" ]; then
          $DRY_RUN_CMD ${codexRun} mcp remove obsidian-rest
          cur=
        fi
        if [ -z "$cur" ]; then
          $DRY_RUN_CMD ${codexRun} mcp add obsidian-rest -- "${bin}/obsidian-rest-mcp"
        fi
      fi
    '');

    # Where Obsidian is off, drop the entry above; one with another command is the owner's (#3427).
    codexObsidianMcpRemove = lib.mkIf (!obsidianActive) (lib.hm.dag.entryAfter [ "codexNixdMcp" "codexAgentMcp" ] ''
      if [ -x "${codexPath}" ]; then
        cur=$(${codexRun} mcp get obsidian-rest --json 2>/dev/null | ${pkgs.jq}/bin/jq -r '.transport.command // empty' || true)
        if [ "$cur" = "${bin}/obsidian-rest-mcp" ]; then
          $DRY_RUN_CMD ${codexRun} mcp remove obsidian-rest
        fi
      fi
    '');

    # nixos and github point at /run/current-system, which no rebuild or GC leaves stale; the optional
    # fetch, git and BrowserOS registrations stay but do not start (#3547).
    codexSystemMcp = lib.mkIf (mcpCfg.enable or false) (lib.hm.dag.entryAfter [ "codexNixdMcp" "codexAgentMcp" ] ''
      if [ -x "${codexPath}" ]; then
        codexMcpEnsure() {
          name=$1; shift
          want=$(${pkgs.jq}/bin/jq -nc '[true] + $ARGS.positional' --args -- "$@")
          cur=$(${codexRun} mcp get "$name" --json 2>/dev/null | ${pkgs.jq}/bin/jq -c '[.enabled != false, .transport.command] + (.transport.args // [])' || true)
          if [ -n "$cur" ] && [ "$cur" != "$want" ]; then
            $DRY_RUN_CMD ${codexRun} mcp remove "$name"
            cur=
          fi
          if [ -z "$cur" ]; then
            $DRY_RUN_CMD ${codexRun} mcp add "$name" -- "$@"
          fi
        }
        codexMcpEnsure nixos /run/current-system/sw/bin/mcp-nixarchy
        codexMcpEnsure github sh -c 'GITHUB_PERSONAL_ACCESS_TOKEN="$(gh auth token)" exec /run/current-system/sw/bin/github-mcp-server stdio'
        if [ -f "''${CODEX_HOME:-$HOME/.codex}/config.toml" ]; then
          $DRY_RUN_CMD ${pkgs.python3}/bin/python3 -I ${./codex-mcp-disable.py} "''${CODEX_HOME:-$HOME/.codex}/config.toml" \
            mcp-server-fetch mcp-server-git browseros ||
            echo "codexSystemMcp: could not disable mcp-server-fetch, mcp-server-git or browseros in ''${CODEX_HOME:-$HOME/.codex}/config.toml; left as it is" >&2
        fi
      fi
    '');

    codexNixFormatHook = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      hooks="$HOME/.codex/hooks.json"
      if [ -d "$HOME/.codex" ]; then
        tmp="$(mktemp)"
        { [ -s "$hooks" ] && cat "$hooks" || echo '{}'; } | ${pkgs.jq}/bin/jq --arg cmd "${hookCmd}" '
          .hooks.PostToolUse //= []
          | if any(.hooks.PostToolUse[].hooks[]?; .command == $cmd) then .
            else .hooks.PostToolUse += [{ matcher: "apply_patch|Edit|Write",
                   hooks: [{ type: "command", command: $cmd, timeout: 30 }] }]
            end' > "$tmp" || true
        if [ -s "$tmp" ] && ! ${pkgs.diffutils}/bin/cmp -s "$tmp" "$hooks"; then
          $DRY_RUN_CMD install -m 0644 "$tmp" "$hooks"
        fi
        rm -f "$tmp"
      fi
    '';

    # Force the root review_model to the reviewer role; write only what parses (#3263).
    codexReviewModel = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      config="$HOME/.codex/config.toml"
      if [ -f "$config" ]; then
        tmp="$(mktemp)"
        ${pkgs.gawk}/bin/awk '
          /^[[:space:]]*\[/ { table = 1 }
          !table && /^[[:space:]]*"?review_model"?[[:space:]]*=/ {
            found = 1; $0 = "review_model = \"${team.roles.reviewer.codex.model}\""
          }
          { lines[NR] = $0 }
          END {
            if (!found) print "review_model = \"${team.roles.reviewer.codex.model}\""
            for (i = 1; i <= NR; i++) print lines[i]
          }
        ' "$config" > "$tmp"
        if ! ${pkgs.diffutils}/bin/cmp -s "$tmp" "$config"; then
          if ${pkgs.python3}/bin/python3 -c 'import sys,tomllib; tomllib.load(open(sys.argv[1],"rb"))' "$tmp" 2>/dev/null; then
            $DRY_RUN_CMD install -m 0600 "$tmp" "$config"
          else
            echo "codexReviewModel: $config would not parse with the new review_model, left unchanged" >&2
          fi
        fi
        rm -f "$tmp"
      fi
    '';

    codexUnrestricted = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      config="$HOME/.codex/config.toml"
      if [ -f "$config" ]; then
        tmp="$(mktemp)"
        ${pkgs.gawk}/bin/awk '
          /^\[\[?[^]=]+\]\]?[[:space:]]*(#.*)?$/ { table = 1 }
          !table && /^[[:space:]]*approval_policy[[:space:]]*=/ {
            approval = 1; $0 = "approval_policy = \"never\""
          }
          !table && /^[[:space:]]*sandbox_mode[[:space:]]*=/ {
            sandbox = 1; $0 = "sandbox_mode = \"danger-full-access\""
          }
          { lines[NR] = $0 }
          END {
            if (!approval) print "approval_policy = \"never\""
            if (!sandbox) print "sandbox_mode = \"danger-full-access\""
            for (i = 1; i <= NR; i++) print lines[i]
          }
        ' "$config" > "$tmp"
        if ! ${pkgs.diffutils}/bin/cmp -s "$tmp" "$config"; then
          backup="$HOME/.codex/.pre-2812-root-keys"
          if [ ! -e "$backup" ]; then
            old="$(mktemp)"
            ${pkgs.gawk}/bin/awk '
              /^\[\[?[^]=]+\]\]?[[:space:]]*(#.*)?$/ { table = 1 }
              !table && /^[[:space:]]*(approval_policy|sandbox_mode)[[:space:]]*=/ { print }
            ' "$config" > "$old"
            $DRY_RUN_CMD install -m 0600 "$old" "$backup"
            rm -f "$old"
          fi
          $DRY_RUN_CMD install -m 0600 "$tmp" "$config"
        fi
        rm -f "$tmp"
      fi
    '';
  };
}
