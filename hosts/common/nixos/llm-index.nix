# nixarchy-llm-index: local document and code index on p620 and razer, served
# to agents over MCP (#2882). Each host sets its public source path; ~/Documents
# is private. Only the public server is registered in Claude Code, Codex and agy.
# The shell plugin (Super+Ctrl+Alt+I, menu entry) comes from the same flake input.
{ config, lib, inputs, pkgs, ... }:
let
  contextMode = config.features.ai.contextMode or false; # system flag, read here for the nested HM module (#3683)
  hostCfg = config.local.llmIndex;

  # The owner's index and server, or (forAgent) the agent's public-only server without an indexer (#3677).
  userModule = forAgent:
    { config, lib, pkgs, osConfig, ... }:
    let
      # Each client by store path, never a profile wrapper (#3677).
      clients = lib.concatStringsSep " " (
        lib.optional (config.programs.claude-code.enable or false) "claude=${config.programs.claude-code.package}/bin/claude"
        ++ lib.optional (config.programs.codex-cli.enable or false) "codex=${config.programs.codex-cli.package}/bin/codex"
        ++ lib.optional ((osConfig.features.ai.enable or false) && (osConfig.features.ai.antigravity-cli or false))
          "agy=${pkgs.customPkgs.antigravity-cli}/bin/agy"
      );
      cfg = config.services.llm-index;
      jq = "${pkgs.jq}/bin/jq";
      want = cfg.mcpServers.public;
      wantJson = builtins.toJSON { inherit (want) command args; };
      upstream = inputs.nixarchy-llm-index.packages.${pkgs.stdenv.hostPlatform.system}.default;
      # bin/llm-index refuses `mcp --tier private` outside the llm-docs sandbox (#3672);
      # a store-bash shebang, because the sandbox has no /usr/bin/env
      guard = pkgs.writeShellScript "llm-index"
        (builtins.replaceStrings [ "@real@" ] [ "${upstream}/bin/llm-index" ] (builtins.readFile ./llm-index-guard.sh));
    in
    {
      imports = [ inputs.nixarchy-llm-index.homeManagerModules.default ];

      assertions = [{
        assertion = !(lib.any (a: lib.hasInfix "private" a) want.args);
        message = "llm-index: agents must only get the public tier";
      }];

      services.llm-index = {
        # upstream resolves the binary with lib.getExe, so mainProgram must name it
        package = pkgs.symlinkJoin {
          name = "llm-index-guarded";
          paths = [ upstream ];
          postBuild = "rm $out/bin/llm-index && install -m755 ${guard} $out/bin/llm-index";
          meta = upstream.meta // { mainProgram = "llm-index"; };
        };
        # the activation below registers the server itself, under the name "llm-index"
        registerPublic = false;
      } // lib.optionalAttrs (!forAgent) {
        enable = true;
        roots = {
          source = {
            path = hostCfg.sourcePath;
            tier = "public";
          };
          docs.path = "${config.home.homeDirectory}/Documents"; # private by default
        };
        exclude.paths = hostCfg.excludePaths;
        limits.memoryMaxMb = 2048; # the 1 GB default throttled at 768 MB in the trial
      };
    } // lib.optionalAttrs forAgent {
      # #3677 step 8: no indexer; the server reads the public snapshot copy the refresh unit keeps here.
      # The public root only: the server returns no hits outside a declared root.
      xdg.configFile."llm-index/config.toml".text = ''
        state_dir = "${config.xdg.stateHome}/llm-index"
        [[root]]
        name = "source"
        path = "${hostCfg.sourcePath}"
        tier = "public"
      '';
    } // lib.optionalAttrs (!forAgent) {
      programs.nixarchy.plugins."olafkfreund.llm-index".src =
        inputs.nixarchy-llm-index.packages.${pkgs.stdenv.hostPlatform.system}.plugin;
      local.omarchy.enableOnce = [ "olafkfreund.llm-index" ];
    } // {
      # Every `home` key lives in this last set: `//` is shallow, so a `home` above would be replaced (#3718).
      home.packages = [ cfg.package ];
      home.file.".claude/rules/llm-index.md".text = cfg.agentInstructions + "\n" + builtins.readFile ./llm-index-private.md
      + lib.optionalString contextMode "\nllm-index finds files on this machine. ctx_search searches output that context-mode indexed for this project; pass scope: session to limit it to this session.\n";

      # Converge each client's `llm-index` entry on the current store path; write only
      # on a difference. Never `exit`: activation entries are one script.
      home.activation.llmIndexMcp = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        _llm_want=$(echo ${lib.escapeShellArg wantJson} | ${jq} -cS .)
        for _llm_p in ${clients}; do
          _llm_c=''${_llm_p%%=*}; _llm_b=''${_llm_p#*=}
          [ -x "$_llm_b" ] || continue
          # Read the current entry. A read error skips the client; only "no entry" or a
          # different entry leads to a write, so a broken read never removes anything.
          _llm_ok=1
          case "$_llm_c" in
            claude) _llm_f="$HOME/.claude.json" ;;
            agy) _llm_f="$HOME/.gemini/config/mcp_config.json" ;;
            codex) _llm_f="" ;;
          esac
          if [ -n "$_llm_f" ]; then
            if [ ! -e "$_llm_f" ]; then _llm_have=""
            else _llm_have=$(${jq} -cS '.mcpServers["llm-index"] // empty | {command, args}' "$_llm_f") || _llm_ok=0
            fi
          else
            _llm_have=$(AGENT_GUARD_OWNER=1 AGENT_GUARD_VIA=activation "$_llm_b" mcp list --json | ${jq} -cS '.[] | select(.name == "llm-index") | .transport | {command, args}') || _llm_ok=0
          fi
          if [ "$_llm_ok" != 1 ]; then
            echo "llm-index: could not read the $_llm_c MCP config; left unchanged"
          elif [ "$_llm_have" != "$_llm_want" ]; then
            _llm_s=""; [ "$_llm_c" = claude ] && _llm_s="-s user"
            if [[ -v DRY_RUN ]]; then
              echo "llm-index: would register in $_llm_c"
            else
              # An entry is removed only when one exists; a failed add is retried next activation.
              [ -z "$_llm_have" ] || AGENT_GUARD_OWNER=1 AGENT_GUARD_VIA=activation "$_llm_b" mcp remove $_llm_s llm-index >/dev/null 2>&1 || true
              if AGENT_GUARD_OWNER=1 AGENT_GUARD_VIA=activation "$_llm_b" mcp add $_llm_s llm-index -- ${lib.escapeShellArgs ([ want.command ] ++ want.args)} >/dev/null 2>&1; then
                echo "llm-index: registered in $_llm_c"
              else
                echo "llm-index: could not register in $_llm_c"
              fi
            fi
          fi
        done
        # agent-mcp prefers a project-local Claude entry over the user-level public one (#3670):
        # remove any, by key presence (a null override counts), through Claude's own config writer.
        _llm_cf="$HOME/.claude.json"
        # The package by store path: the profile's `claude` runs as `agent` where features.agentUser is on (#3677).
        _llm_cl=${lib.optionalString (config.programs.claude-code.enable or false) "${config.programs.claude-code.package}/bin/claude"}
        if [ -n "$_llm_cl" ] && [ -e "$_llm_cf" ]; then
          ${jq} -r '.projects // {} | to_entries[] | select((.value.mcpServers // {}) | has("llm-index")) | .key' "$_llm_cf" 2>/dev/null \
            | while IFS= read -r _llm_p; do
              if [[ -v DRY_RUN ]]; then
                echo "llm-index: would remove the project-local entry in $_llm_p"
              elif [ -d "$_llm_p" ] && (cd "$_llm_p" && AGENT_GUARD_OWNER=1 AGENT_GUARD_VIA=activation "$_llm_cl" mcp remove -s local llm-index >/dev/null 2>&1); then
                echo "llm-index: removed the project-local entry in $_llm_p"
              else
                echo "llm-index: could not remove the project-local entry in $_llm_p; run: claude mcp remove -s local llm-index"
              fi
            done
        fi
      '';
    };
in
{
  imports = [ ./omarchy-enable-once.nix ./llm-docs.nix ];

  options.local.llmIndex = {
    sourcePath = lib.mkOption {
      type = lib.types.str;
      description = "Real path of the public source root (no symlink component).";
    };
    excludePaths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Paths under a root to leave out of the index.";
    };
    steer.enable = lib.mkEnableOption "steering identifier Grep calls to the llm-index search (#3671)";
  };

  config.local.omarchy.keys.extra = [
    {
      key = "SUPER + CTRL + ALT + I";
      description = "llm-index";
      action = "omarchy-shell shell toggle olafkfreund.llm-index '{}'";
    }
  ];
  # Claude hooks: deny an identifier Grep once and name the search call; a note at session start (#3671).
  config.modules.programs.claude-code-managed.extraHooks = lib.mkIf hostCfg.steer.enable (
    let
      want = config.home-manager.users.olafkfreund.services.llm-index.mcpServers.public;
      script = pkgs.writeText "llm-index-steer.py" (builtins.replaceStrings
        [ "@root@" "@rootname@" "@exclude@" "@mcp@" ]
        # "source" is the public root's name in services.llm-index.roots below
        [ hostCfg.sourcePath "source" (builtins.toJSON hostCfg.excludePaths) (builtins.toJSON ([ want.command ] ++ want.args)) ]
        (builtins.readFile ./llm-index-steer.py));
      hook = mode: [{ type = "command"; command = "${pkgs.python3}/bin/python3 -I ${script} ${mode}"; timeout = 5; }];
    in
    {
      PreToolUse = [{ matcher = "^Grep$"; hooks = hook "pre"; }];
      SessionStart = [{ hooks = hook "start"; }];
    }
  );

  config.programs.nixarchy.menu.extraEntries."apps.llm-index" = {
    icon = "";
    label = "llm-index";
    description = "Index status and settings · Super+Ctrl+Alt+I";
    aliases = [ "llm-index" "index" "search index" ];
    action = "omarchy-shell shell toggle olafkfreund.llm-index '{}'";
  };

  config.home-manager.users.olafkfreund = userModule false;
  config.home-manager.users.agent = lib.mkIf (config.features.agentUser.enable or false) (userModule true);
}
