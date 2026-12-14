# agent-mcp: package and config for cross-agent runs (#3316).
{ config, lib, pkgs, antigravityGuard, ... }:
let
  dev = config.features.development;
  team = import ../../modules/programs/agent-team.nix;

  roles = lib.mapAttrs
    (_: r: r // {
      # agy model names carry the effort.
      agy.model = "${r.agy.model}-${r.agy.effort}";
    })
    team.roles;

  # Verify the managed Codex guard registration before implementation (#2757).
  codexGuardProbe = ''
    q='[.hooks.PreToolUse[].hooks[] | select(.command == "/etc/codex/hooks/coder-guard")] | length'
    n=$(${pkgs.yq-go}/bin/yq -p toml -o json "$q" /etc/codex/requirements.toml 2>/dev/null)
    [ "$n" -ge 1 ] 2>/dev/null
  '';

  guard = path: [{ inherit path; kind = "executable"; }];

  # Where this user has an llm-index server config, the indexer's own or the agent's snapshot reader (#3677).
  llmIndexChild = lib.optionals (config.xdg.configFile ? "llm-index/config.toml") [ "llm-index" ];
  llmIndexAttr = lib.optionalAttrs (llmIndexChild != [ ]) { child_mcp = llmIndexChild; };

  settings = {
    # Worker permissions are per-user options (#2812); review and ask stay read-only.
    roles = lib.recursiveUpdate roles {
      manager = llmIndexAttr;
      worker = llmIndexAttr // {
        claude.permission_mode = dev.agentMcpClaudeWorker;
        codex.sandbox = dev.agentMcpCodexWorker;
        agy.permission_mode = dev.agentMcpAgyWorker;
        skills = [ "*" ];
      };
      # Workers and reviewers may be given any trusted skill (agent-mcp #110); explorers run light models.
      reviewer = llmIndexAttr // {
        skills = [ "*" ];
      };
      # Explorers may search the web (agent-mcp #106 lean tool lists).
      explorer = llmIndexAttr // {
        claude.lean.tools = [ "Bash" "Read" "Glob" "Grep" "ToolSearch" "WebSearch" ];
      };
    };
    backends = {
      claude.allow_unverified = true;
      codex.allow_unverified = true;
      agy = {
        enabled = team.agyTarget;
        allow_unverified = true;
        binary = "${antigravityGuard.binary}";
      };
    };
    policy = {
      protected_paths = [ "~/.config/nixos" ];
      required_guards = {
        claude = guard "/etc/claude-code/hooks/coder-guard";
        codex = guard "/etc/codex/hooks/coder-guard";
        agy = guard "/etc/antigravity/hooks/coder-guard";
      };
      guard_probe.codex = [ "${pkgs.bash}/bin/sh" "-c" codexGuardProbe ];
      guard_probe.agy = [ "${antigravityGuard.probe}" ];
      coder_markers = {
        codex.CODEX_CODER = "1";
        agy.AGY_CODER = "1";
      };
    };
    # agent-mcp #118 cheapest-first routing (#3697): cold history starts on today's tier pairs. Only routed runs in
    # risky domains get a floor; with no role or tier floors, no run that works today is checked or refused.
    routing = {
      inherit (team) ladder;
      start = { light = "r0"; standard = "r1"; heavy = "r3"; };
      floors = {
        domains = { security = "r2"; secrets = "r2"; deploy = "r2"; };
      };
    };
    herdr.enabled = true;
    # agent-mcp #38: the backend a run gets when the caller names none (team policy: research and reviews go
    # to Codex from a Claude manager; workers are Claude).
    defaults = {
      kinds = { review = "codex"; ask = "codex"; };
      roles.worker = "claude";
    };
  } // lib.optionalAttrs config.features.desktop.enable {
    # agent-mcp #40: a desktop notification when a run finishes (fixed fields only).
    notifications.on_finish = [ "${pkgs.libnotify}/bin/notify-send" "agent-mcp" "{backend} {kind} {state}" ];
  };

  raw = (pkgs.formats.json { }).generate "agent-mcp-config-unchecked.json" settings;

  # A config agent-mcp rejects fails the build.
  configFile = pkgs.runCommand "agent-mcp-config.json" { nativeBuildInputs = [ pkgs.agent-mcp ]; } ''
    export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_STATE_HOME="$TMPDIR/state"
    mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_STATE_HOME"
    AGENT_MCP_CONFIG=${raw} agent-mcp runs list
    cp ${raw} "$out"
  '';
in
{
  config = lib.mkIf (dev.enable && dev.agentMcp) {
    home.packages = [ pkgs.agent-mcp ];
    xdg.configFile."agent-mcp/config.json".source = configFile;
  };
}
