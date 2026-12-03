# Weekly agent usage review (#3376): scripts/agent-usage.py as a command and an owner user unit.
{ config, lib, pkgs, username, ... }:
let
  cfg = config.features.agent-usage;
  python = pkgs.python3.withPackages (ps: [ ps.mcp ps.httpx ]);
  busModule = "${pkgs.customPkgs.agent-bus-mcp}/share/agent-bus-mcp";
  agent-usage = pkgs.stdenvNoCC.mkDerivation {
    pname = "agent-usage";
    version = "1";
    dontUnpack = true;
    nativeBuildInputs = [ pkgs.makeWrapper ];
    doCheck = true;
    doInstallCheck = true;

    checkPhase = ''
      runHook preCheck
      mkdir t
      cp ${../../scripts/agent-usage.py} t/agent-usage.py
      cp ${../../scripts/measure-bash-output.py} t/measure-bash-output.py
      cp ${../../scripts/test_agent_usage.py} t/test_agent_usage.py
      ${python}/bin/python -I t/test_agent_usage.py
      runHook postCheck
    '';

    installPhase = ''
      runHook preInstall
      install -Dm644 ${../../scripts/agent-usage.py} $out/share/agent-usage/agent-usage.py
      install -Dm644 ${../../scripts/measure-bash-output.py} $out/share/agent-usage/measure-bash-output.py
      makeWrapper ${python}/bin/python $out/bin/agent-usage \
        --add-flags "-I $out/share/agent-usage/agent-usage.py" \
        --add-flags "--bus-module ${busModule}" \
        --add-flags "--justfile ${../../Justfile}" \
        --set-default AGENT_BUS_NAME agent-usage \
        --set-default MATRIX_HOMESERVER https://matrix.freundcloud.org.uk \
        --set-default MATRIX_SERVER_NAME freundcloud.org.uk \
        --set-default MATRIX_REGISTRATION_TOKEN_FILE ${secrets."matrix-registration-token".path} \
        --set-default MATRIX_ADMIN_TOKEN_FILE ${secrets."agent-bus-matrix-token".path}
      runHook postInstall
    '';

    installCheckPhase = ''
      runHook preInstallCheck
      mkdir -p fx/p
      now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
      echo '{"timestamp":"'"$now"'","message":{"content":[{"type":"tool_use","id":"a","name":"Read","input":{"file_path":"x"}}]}}' > fx/p/s.jsonl
      echo '{"timestamp":"'"$now"'","message":{"content":[{"type":"tool_result","tool_use_id":"a","content":"12345678"}]}}' >> fx/p/s.jsonl
      $out/bin/agent-usage --stdout --no-post --glob "$PWD/fx/*/*.jsonl" --runs "$PWD/fx/runs" > report.md
      grep -q '^# Agent usage review' report.md
      grep -q '^- Read: 2 (100%' report.md
      ${python}/bin/python -I -c 'import sys; sys.path.insert(0, "${busModule}"); from agent_bus_mcp import post; assert callable(post)'
      runHook postInstallCheck
    '';
  };
  secrets = config.age.secrets;
in
{
  options.features.agent-usage = {
    enable = lib.mkEnableOption "the weekly agent usage review";
    timer = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Run the review every Monday 08:00 (off until two manual weeks have been checked).";
    };
  };

  config = lib.mkIf cfg.enable {
    # Hardening exception: a user unit that reads ~/.claude, so no ProtectHome and no DynamicUser (AGENTS.md rule 2).
    home-manager.users.${username} = {
      home.packages = [ agent-usage ];
      systemd.user.services.agent-usage = {
        Unit.Description = "Weekly agent usage review";
        Service = {
          Type = "oneshot";
          # The wrapper carries the bus settings, so manual runs post the same way.
          ExecStart = "${agent-usage}/bin/agent-usage";
        };
      };
      systemd.user.timers = lib.optionalAttrs cfg.timer {
        agent-usage = {
          Unit.Description = "Weekly agent usage review";
          Timer = {
            OnCalendar = "Mon 08:00";
            Persistent = true;
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };
    };
  };
}
