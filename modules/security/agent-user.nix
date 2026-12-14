# A separate Unix user for coding agents, without sudo, Docker or the owner's files (#3677).
# Design: spec/2026-12-14-3677-agent-user.md. Off restores today's behaviour.
{ config, lib, pkgs, ... }:
with lib; let
  cfg = config.features.agentUser;
  inherit (cfg) owner;

  # The only root work the agent may ask for: deploy the fetched `main` commit, nothing else.
  deployScript = pkgs.writeShellScript "agent-deploy" ''
    set -euo pipefail
    repo=${escapeShellArg cfg.deploy.repo}
    # As the owner, from the public URL with no credentials; the working tree is never read.
    # No global or system git config: an insteadOf rewrite to SSH would need the owner's keys.
    runuser -u ${owner} -- env GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$repo" fetch --no-tags ${escapeShellArg cfg.deploy.source} \
      +refs/heads/main:refs/remotes/origin/main
    sha=$(runuser -u ${owner} -- git -C "$repo" rev-parse --verify 'refs/remotes/origin/main^{commit}')
    [[ $sha =~ ^[0-9a-f]{40}$ ]] || { echo "agent-deploy: bad commit id: $sha" >&2; exit 1; }
    echo "agent-deploy: switching ${cfg.deploy.host} to $sha"
    # The lock scripts/deploy-hold.sh and the guarded upgrade take; a held lock fails this unit.
    exec flock -n /run/lock/nixos-deploy.lock ${pkgs.bash}/bin/bash -c '
      for m in drain runners-closed; do
        if [ -e "/var/lib/guarded-upgrade/$m" ]; then
          echo "agent-deploy: unfinished runner drain (/var/lib/guarded-upgrade/$m); the owner recovers it" >&2
          exit 1
        fi
      done
      exec ${cfg.deploy.switchCommand} "git+file://$1?rev=$2#$3"
    ' agent-deploy "$repo" "$sha" ${escapeShellArg cfg.deploy.host}
  '';
in
{
  options.features.agentUser = {
    enable = mkEnableOption "the separate `agent` user for coding agents (#3677)";

    owner = mkOption {
      type = types.str;
      default = "olafkfreund";
      description = "The owner whose files the agent must not reach.";
    };

    deploy = {
      source = mkOption {
        type = types.str;
        default = "https://github.com/olafkfreund/nixos_config.git";
        description = "Public URL agent-deploy fetches `main` from. The VM test points it at a local fixture.";
      };
      repo = mkOption {
        type = types.str;
        default = "/etc/nixos";
        description = "The owner's checkout the commit is fetched into and built from (never its working tree).";
      };
      host = mkOption {
        type = types.str;
        default = config.networking.hostName;
        defaultText = literalExpression "config.networking.hostName";
        description = "The flake host agent-deploy switches, fixed at build time.";
      };
      switchCommand = mkOption {
        type = types.str;
        default = "${config.system.build.nixos-rebuild}/bin/nixos-rebuild switch --flake";
        defaultText = literalExpression ''"''${config.system.build.nixos-rebuild}/bin/nixos-rebuild switch --flake"'';
        description = "Takes the flake reference as its last argument. The VM test replaces it with a stub.";
      };
    };
  };

  config = mkIf cfg.enable {
    users.groups.agent = { };
    # Declared alone, not through hostUsers: no wheel, docker, ydotool, input, libvirtd or users.
    users.users.agent = {
      isNormalUser = true;
      group = "agent";
      extraGroups = mkForce [ ];
      home = "/home/agent";
      homeMode = "700";
      createHome = true;
      hashedPassword = "!"; # no password login
      linger = true;
      description = "Coding agents (#3677)";
    };
    services.openssh.settings.DenyUsers = [ "agent" ];

    # Its own Home Manager user: agent modules only, its own config homes and logins.
    home-manager.users.agent = import ../../Users/agent/p620_home.nix;

    # 0755 today, so any uid could read it.
    systemd.tmpfiles.rules = [ "z /home/${owner}/Documents 0700 ${owner} users -" ];

    # 00- so it is evaluated before the repo's other rules: for agent, NO to everything but one unit start.
    environment.etc."polkit-1/rules.d/00-agent.rules".text = ''
      polkit.addRule(function (action, subject) {
        if (subject.user !== "agent") { return polkit.Result.NOT_HANDLED; }
        if (action.id === "org.freedesktop.systemd1.manage-units" &&
            action.lookup("unit") === "agent-deploy.service" &&
            action.lookup("verb") === "start") {
          return polkit.Result.YES;
        }
        return polkit.Result.NO;
      });
    '';

    # Hardening exception (AGENTS.md): root, no ProtectSystem or ProtectHome, like nixos-upgrade.service,
    # because a switch writes the system profile, /boot, /etc and /run/lock, and /etc/nixos lives in the
    # owner's home. It takes no arguments and builds only the fetched `main` commit.
    systemd.services.agent-deploy = {
      description = "Deploy origin/main for the agent user (#3677)";
      path = with pkgs; [ coreutils git util-linux config.nix.package ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = deployScript;
      };
    };

    # The agent must not enrol bus identities itself; it is outside `users`.
    age.secrets.matrix-registration-token.mode = mkForce "0640";

    assertions = [{
      assertion = !(elem "users" config.users.users.agent.extraGroups) && config.users.users.agent.group == "agent";
      message = "features.agentUser: agent must stay outside `users`, or root:users 0640 files open to it.";
    }];
  };
}
