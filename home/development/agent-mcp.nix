# agent-mcp: package and config for cross-agent runs (#3316).
{ config, lib, pkgs, antigravityGuard, osConfig ? null, ... }:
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
      } // lib.optionalAttrs (host == "p510") {
        # The owner signs in to agy there over ssh, and agy finds that login only when it sees an ssh session.
        extra_env = [ "SSH_CONNECTION" ];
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

  # agent-mcp #124: re-probe after a CLI version change, and daily. Replaces agy-guard-probe-auto (#3440).
  agyConfig = config.programs.antigravityConfig;
  host = if osConfig != null then osConfig.networking.hostName else "unknown-host";
  secrets = if osConfig != null then osConfig.age.secrets or { } else { };
  # The owner's bus identity, as in claude-code-mcp.nix; no bus line where the tokens are not deployed.
  # The agent account cannot read the owner's tokens (agent-user.nix): no bus line there, the issue still is.
  busPost = lib.optionalString
    (config.home.username != "agent" && secrets ? "matrix-registration-token" && secrets ? "agent-bus-matrix-token")
    (
      toString (pkgs.writeShellScript "agent-mcp-reprobe-bus" ''
        export MATRIX_HOMESERVER=https://matrix.freundcloud.org.uk MATRIX_SERVER_NAME=freundcloud.org.uk
        export MATRIX_REGISTRATION_TOKEN_FILE=${secrets."matrix-registration-token".path}
        export MATRIX_ADMIN_TOKEN_FILE=${secrets."agent-bus-matrix-token".path}
        export AGENT_BUS_NAME=agent-mcp-reprobe-${host}
        export PYTHONPATH=${pkgs.customPkgs.agent-bus-mcp}/share/agent-bus-mcp
        exec ${pkgs.python3.withPackages (ps: [ ps.mcp ps.httpx ])}/bin/python -c \
          'import sys; from agent_bus_mcp import post; post(text=sys.argv[1])' "$1"
      ''));
  reprobe = pkgs.writeShellApplication {
    name = "agent-mcp-reprobe";
    runtimeInputs = [ pkgs.coreutils pkgs.gnugrep pkgs.jq ];
    # No errexit: the script reads each doctor's exit status itself.
    bashOptions = [ "nounset" "pipefail" ];
    text = builtins.readFile ./agent-mcp-reprobe.sh;
  };
  reprobePath = "${config.home.profileDirectory}/bin:/run/current-system/sw/bin";
  reprobeOn = agyConfig.autoProbe;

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

    # Owner unit: it needs the owner's CLI and gh logins in $HOME (AGENTS.md rule 2 exception).
    systemd.user.services.agent-mcp-reprobe = lib.mkIf reprobeOn {
      Unit.Description = "Re-probe agent-mcp backends after a CLI version change (agent-mcp #124)";
      Service = {
        Type = "oneshot";
        ExecStart = "${reprobe}/bin/agent-mcp-reprobe run";
        Environment = [
          "PATH=${reprobePath}"
          "REPROBE_HOST=${host}"
          "REPROBE_GH=${agyConfig.probeGh}"
          "REPROBE_BUS=${busPost}"
          "REPROBE_AGY=${if team.agyTarget && agyConfig.enable then "1" else "0"}"
        ] ++ lib.optional (host == "p510") "SSH_CONNECTION=reprobe"; # as extra_env above: any value finds agy's login
        TimeoutStartSec = "45min";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ "%h" "%t" ];
      };
    };
    systemd.user.timers.agent-mcp-reprobe = lib.mkIf reprobeOn {
      Unit.Description = "Daily agent-mcp re-probe and failure retry (agent-mcp #124)";
      Timer = { OnCalendar = "daily"; Persistent = true; RandomizedDelaySec = "1h"; };
      Install.WantedBy = [ "timers.target" ];
    };
    home.activation.agentMcpReprobe = lib.mkIf reprobeOn (lib.hm.dag.entryAfter [ "reloadSystemd" "antigravityCoderGuardHook" ] ''
      if [ "$(PATH=${reprobePath}:$PATH ${reprobe}/bin/agent-mcp-reprobe check)" = start ]; then
        PATH=${reprobePath}:$PATH $DRY_RUN_CMD ${reprobe}/bin/agent-mcp-reprobe queue || true
      fi
    '');
  };
}
