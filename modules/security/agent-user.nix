# A separate Unix user for coding agents, without sudo, Docker or the owner's files (#3677).
# Design: spec/2026-12-14-3677-agent-user.md. Off restores today's behaviour.
{ config, lib, options, pkgs, ... }:
with lib; let
  cfg = config.features.agentUser;
  inherit (cfg) owner;

  # pkgs carries the guard overlay below, so these are the guarded copies.
  guarded = {
    claude = "${pkgs.claude-code-native}/bin/claude";
    codex = "${pkgs.codex}/bin/codex";
    agy = "${config.features.ai.agyPackage or pkgs.customPkgs.antigravity-cli}/bin/agy";
  };
  agentPath = "/etc/profiles/per-user/agent/bin:/run/wrappers/bin:/run/current-system/sw/bin:/home/agent/.local/bin"; # last: codex-project

  # As agent: enter /home/agent/src/<name> (or /home/agent for "-") and run the command. Never falls back.
  agentEnter = pkgs.writeShellApplication {
    name = "agent-enter";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      name=''${1:?usage: agent-enter <name|-> [cmd...]}
      shift
      uid=$(id -u)
      export XDG_RUNTIME_DIR=/run/user/$uid DOCKER_HOST=unix:///run/user/$uid/docker.sock
      refuse() {
        echo "agent-as: $1" >&2
        echo "The agent's clones in /home/agent/src:" >&2
        find /home/agent/src -mindepth 1 -maxdepth 1 -printf '  %f\n' >&2 2>/dev/null || :
        echo "Clone it as agent (agent-as - git clone https://github.com/...), or run claude-owner, codex-owner or agy-owner as yourself." >&2
        exit 2
      }
      if [ "$name" = - ]; then
        cd /home/agent
      else
        [[ $name =~ ^[A-Za-z0-9._-]+$ ]] || refuse "bad repository name: $name"
        d=$(realpath -e "/home/agent/src/$name" 2>/dev/null) || refuse "no clone named $name"
        [[ $d == /home/agent/src/?* ]] || refuse "$name resolves outside /home/agent/src"
        [ "$(stat -c %U "$d")" = agent ] || refuse "$d is not the agent's"
        cd "$d"
      fi
      [ $# -gt 0 ] || set -- bash -l
      exec "$@"
    '';
  };

  # As the owner: hand the command to agent-enter with a fixed environment; no shell in between.
  agentAs = pkgs.writeShellScriptBin "agent-as" ''
    if [ $# -lt 1 ]; then echo "usage: agent-as <repo|-> [cmd...]" >&2; exit 2; fi
    name=$1
    shift
    cd /
    exec /run/wrappers/bin/sudo -u agent -H -- ${pkgs.coreutils}/bin/env -i \
      HOME=/home/agent USER=agent LOGNAME=agent PATH=${agentPath} \
      TERM="''${TERM:-dumb}" COLORTERM="''${COLORTERM:-}" LANG="''${LANG:-C.UTF-8}" \
      ${agentEnter}/bin/agent-enter "$name" "$@"
  '';

  # The owner's claude, codex, agy and codex-project: the checkout's origin name, else its basename, else "-".
  wrapper = cmd: pkgs.writeShellScriptBin cmd ''
    name=-
    if top=$(${pkgs.git}/bin/git -c core.fsmonitor=false rev-parse --show-toplevel 2>/dev/null); then
      url=$(${pkgs.git}/bin/git -c core.fsmonitor=false -C "$top" remote get-url origin 2>/dev/null) || url=
      if [ -n "$url" ]; then
        n=''${url%/}; n=''${n%.git}; n=''${n##*/}; name=''${n##*:}
      else
        name=''${top##*/}
      fi
    fi
    exec ${agentAs}/bin/agent-as "$name" ${cmd} "$@"
  '';
  wrappers = pkgs.symlinkJoin {
    name = "agent-as-wrappers";
    paths = [ agentAs (wrapper "claude") (wrapper "codex") (wrapper "agy") (wrapper "codex-project") ];
  };
  # The owner's explicit escape: the guarded binary with the flag, as the owner.
  ownerCmds = pkgs.symlinkJoin {
    name = "agent-owner-commands";
    paths = mapAttrsToList
      (cli: exe: pkgs.writeShellScriptBin "${cli}-owner" ''
        export AGENT_GUARD_OWNER=1 AGENT_GUARD_VIA=owner
        exec ${exe} "$@"
      '')
      guarded;
  };

  # Every executable the owner's PATH may resolve claude, codex or agy to, by realpath (one per line).
  allowed = pkgs.runCommand "agent-allowed-executables" { } ''
    for f in ${wrappers}/bin/* ${ownerCmds}/bin/* ${guarded.claude} ${guarded.codex} ${guarded.agy} \
      ${pkgs.customPkgs.antigravity-cli}/bin/agy ${pkgs.nixi-claude}/bin/claude; do
      realpath -e "$f"
    done | sort -u >$out
  '';

  # Fails, naming the offender, on an unguarded copy the owner's interactive PATH can reach.
  pathCheck = pkgs.writeShellApplication {
    name = "agent-path-check";
    excludeShellChecks = [ "SC2016" ]; # the login shell expands $PATH, not this script
    runtimeInputs = [ pkgs.coreutils pkgs.gnugrep ];
    text = ''
      bad=0
      fail() { echo "agent-user (#3677): $1" >&2; bad=1; }
      [ ! -e "$HOME/.local/share/claude" ] || fail "remove $HOME/.local/share/claude, an unguarded Claude install outside Nix"
      out=$(cd "$HOME" && timeout 60 env -i HOME="$HOME" USER="$USER" LOGNAME="$USER" TERM=dumb \
        ${pkgs.bashInteractive}/bin/bash -ic 'printf "\n@@PATH@@%s\n" "$PATH"' </dev/null 2>/dev/null) || :
      path=$(printf '%s\n' "$out" | sed -n 's/^@@PATH@@//p' | tail -1)
      for d in "/etc/profiles/per-user/$USER/bin" /run/current-system/sw/bin; do
        case ":$path:" in *":$d:"*) ;; *) fail "the interactive PATH lacks $d: $path" ;; esac
      done
      for c in claude codex agy; do
        while IFS= read -r p; do
          r=$(realpath -e "$p")
          grep -Fxq "$r" ${allowed} && continue
          # Omarchy's agent-dispatch script names no CLI binary: it finds the CLI on PATH, and so meets the
          # wrapper or the guard. Any other store script is refused.
          if [[ $r == /nix/store/*/share/omarchy/agent-dispatch/"$c" ]] && [ "$(head -c2 "$r")" = '#!' ] \
            && ! grep -qE '/nix/store/[^[:space:]"]*/bin/(claude|codex|agy)([^[:alnum:]_-]|$)' "$r"; then
            continue
          fi
          fail "$p ($r) is an unguarded $c; remove it"
        done < <(PATH=$path type -aP "$c" || :)
      done
      exit "$bad"
    '';
  };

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

    launch = mkOption {
      type = types.attrsOf types.package;
      internal = true;
      readOnly = true;
      default = { inherit agentEnter wrappers ownerCmds allowed pathCheck; };
      description = "The launch set the owner's Home Manager profile installs (home/development/agent-as.nix).";
    };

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

  config = mkIf cfg.enable (mkMerge [{
    # After the overlays that define these packages; Home Manager uses the same pkgs.
    nixpkgs.overlays = mkAfter [ (import ../../overlays/agent-guard.nix) ];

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
      autoSubUidGidRange = true; # rootless Docker
      description = "Coding agents (#3677)";
    };
    services.openssh.settings.DenyUsers = [ "agent" ];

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

    # The public llm-index tier for the agent (plan step 8): the owner's unit snapshots public.db, never private.db,
    # into a directory only the agent's group reads; on success the agent's unit refreshes its own copy in place.
    systemd.tmpfiles.settings."10-agent-llm-index" = {
      "/var/lib/llm-index-public".d = { user = owner; group = "agent"; mode = "2750"; };
      "/home/agent/.local".d = { user = "agent"; group = "agent"; mode = "0755"; };
      "/home/agent/.local/state".d = { user = "agent"; group = "agent"; mode = "0755"; };
      "/home/agent/.local/state/llm-index".d = { user = "agent"; group = "agent"; mode = "0700"; };
    };
    systemd.services.llm-index-public-snapshot = {
      description = "Snapshot the owner's public llm-index for the agent user (#3677)";
      unitConfig = {
        ConditionPathExists = "/home/${owner}/.local/state/llm-index/public.db";
        OnSuccess = [ "llm-index-agent-refresh.service" ];
      };
      serviceConfig = {
        Type = "oneshot";
        User = owner;
        UMask = "0027";
        ProtectSystem = "strict";
        ProtectHome = "tmpfs";
        BindPaths = [ "/home/${owner}/.local/state/llm-index" ]; # sqlite needs the -shm of a WAL database
        ReadWritePaths = [ "/var/lib/llm-index-public" ];
        NoNewPrivileges = true;
        PrivateTmp = true;
      };
      script = ''
        ${pkgs.sqlite}/bin/sqlite3 /home/${owner}/.local/state/llm-index/public.db \
          ".timeout 5000" ".backup /var/lib/llm-index-public/public.db.tmp"
        # a WAL snapshot needs a -shm beside it, which the agent cannot create in this directory
        ${pkgs.sqlite}/bin/sqlite3 /var/lib/llm-index-public/public.db.tmp "PRAGMA journal_mode=DELETE;" >/dev/null
        mv -f /var/lib/llm-index-public/public.db.tmp /var/lib/llm-index-public/public.db
      '';
    };
    systemd.timers.llm-index-public-snapshot = {
      wantedBy = [ "timers.target" ];
      timerConfig = { OnBootSec = "5min"; OnUnitActiveSec = "30min"; };
    };
    systemd.services.llm-index-agent-refresh = {
      description = "Refresh the agent user's copy of the public llm-index (#3677)";
      unitConfig.ConditionPathExists = "/var/lib/llm-index-public/public.db";
      serviceConfig = {
        Type = "oneshot";
        User = "agent";
        ProtectSystem = "strict";
        ProtectHome = "tmpfs";
        BindPaths = [ "/home/agent/.local/state/llm-index" ];
        NoNewPrivileges = true;
        PrivateTmp = true;
      };
      script = ''
        snap=/var/lib/llm-index-public/public.db
        copy=/home/agent/.local/state/llm-index/public.db
        if [ ! -e "$copy" ]; then
          cp "$snap" "$copy.tmp" && mv -f "$copy.tmp" "$copy"
        elif ! ${pkgs.sqlite}/bin/sqlite3 "$copy" ".timeout 5000" ".restore $snap"; then
          echo "llm-index-agent-refresh: could not restore (the copy may be busy); skipped this round"
        fi
      '';
    };

    # Its own rootless Docker daemon (plan step 7); the owner's rootful one is unchanged. agent-enter sets
    # DOCKER_HOST, so no one else's session gets it.
    virtualisation.docker.rootless = mkIf config.virtualisation.docker.enable {
      enable = true;
      setSocketVariable = false;
    };
    systemd.user.services.docker = mkIf config.virtualisation.docker.enable {
      unitConfig.ConditionUser = mkOverride 40 "agent"; # over nixpkgs "!root" and nixarchy's forced "!@system"
    };

    age.secrets = {
      # The agent must not enrol bus identities itself; it is outside `users`.
      matrix-registration-token.mode = mkForce "0640";
      # The owner's GitHub token, decrypted a second time for the agent (owner decision 2026-12-14).
      agent-github-token = {
        file = ../../secrets/api-github-token.age;
        owner = "agent";
        group = "agent";
        mode = "0400";
      };
    } // optionalAttrs (builtins.pathExists ../../secrets/agent-bus.age) {
      # Its pre-enrolled bus identity; until the owner mints it, the agent has no bus.
      agent-bus = {
        file = ../../secrets/agent-bus.age;
        owner = "agent";
        group = "agent";
        mode = "0400";
      };
    };

    assertions = [{
      assertion = !(elem "users" config.users.users.agent.extraGroups) && config.users.users.agent.group == "agent";
      message = "features.agentUser: agent must stay outside `users`, or root:users 0640 files open to it.";
    }];
  }
    # Its own Home Manager user: agent modules only, its own config homes and logins. Absent in the VM test.
    (optionalAttrs (options ? home-manager) {
      home-manager.users.agent = import ../../Users/agent/p620_home.nix;
    })]);
}
