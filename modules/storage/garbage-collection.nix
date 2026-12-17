# Nix Store Garbage Collection Module
# Automatic cleanup of old generations and unused store paths
{ config
, lib
, pkgs
, ...
}:
let
  inherit (lib) mkOption mkIf mkEnableOption types;
  cfg = config.storage.garbageCollection;
  flock = "${pkgs.util-linux}/bin/flock";
in
{
  options.storage.garbageCollection = {
    enable = mkEnableOption "Enable automatic Nix garbage collection";

    keepGenerations = mkOption {
      # nix-env --delete-generations +0 is refused, so 0 must fail at evaluation.
      type = types.ints.positive;
      default = 5;
      description = "Number of system generations to keep";
    };
  };

  config = mkIf cfg.enable {
    # Count-based cleanup, run before every GC (timer or nix-gc-now). The journal is its only log (#3812).
    systemd.services.nix-generation-cleanup = {
      description = "Clean up old NixOS generations";
      before = [ "nix-gc.service" ];
      wantedBy = [ "nix-gc.service" ];
      path = [ config.nix.package ];
      serviceConfig = {
        Type = "oneshot";
        # Root: it replaces root-owned profile links, so no DynamicUser (AGENTS.md); hardened otherwise (#3784).
        User = "root";
        SuccessExitStatus = [ 75 ];
        Environment = "NIX_REMOTE=daemon";
        NoNewPrivileges = true;
        ProtectHome = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        # No path that may not exist yet: a missing one fails the sandbox (226/NAMESPACE, #3812).
        ReadWritePaths = [ "/nix/var/nix/profiles" "/run/lock" ];
        ExecStart = pkgs.writeShellScript "nix-generation-cleanup" ''
          set -euo pipefail
          echo "Keeping the last ${toString cfg.keepGenerations} generations up to the current one"
          # Not under a deploy: take the deploy lease, or skip this run without failing (#3784).
          # Only a held lease (200) is a skip; any other lock failure fails the unit (#3812).
          exec 9>/run/lock/nixos-deploy.lock
          rc=0; ${flock} -n -E 200 9 || rc=$?
          if [ "$rc" = 200 ]; then echo "deploy lease held; skipping this run"; exit 75; fi
          if [ "$rc" != 0 ]; then echo "deploy lease: flock failed ($rc)"; exit 1; fi
          # +N also keeps generations newer than the current one (after a rollback).
          nix-env --profile /nix/var/nix/profiles/system --delete-generations +${toString cfg.keepGenerations} \
            || { rc=$?; [ "$rc" != 75 ] || rc=1; exit "$rc"; }
          echo "Generation cleanup completed"
        '';
      };
    };

    environment.systemPackages = [
      (pkgs.writeShellScriptBin "nix-gc-status" ''
        echo "==== Nix Garbage Collection Status ===="
        echo ""
        echo "Keep generations: ${toString cfg.keepGenerations}"
        echo ""
        echo "Current Disk Usage:"
        df -h /nix/store | tail -1
        echo ""
        echo "Store Size:"
        du -sh /nix/store 2>/dev/null || echo "Unable to calculate"
        echo ""
        echo "System Generations:"
        nix-env --list-generations --profile /nix/var/nix/profiles/system | tail -10
        echo ""
        echo "Last GC Run (from systemd):"
        systemctl status nix-gc.service | grep -A 3 "Loaded:"
        echo ""
        echo "Next GC Run:"
        systemctl list-timers nix-gc.timer | grep nix-gc
        echo ""
        echo "Recent GC Logs:"
        journalctl -u nix-gc.service -n 20 --no-pager
        echo "========================================"
      '')

      # The one manual GC: both units take the deploy lease themselves, so never wrap this in deploy-hold.sh.
      # 0 collected, 75 skipped because the lease is held (holder named), 1 failed (#3812).
      (pkgs.writeShellScriptBin "nix-gc-now" ''
        set -u
        start=0
        sudo systemctl start nix-gc.service || start=$?
        failed= skipped=
        for u in nix-generation-cleanup.service nix-gc.service; do
          if [ "$(systemctl show -p Result --value "$u")" != success ]; then failed="$failed $u"; fi
          if [ "$(systemctl show -p ExecMainStatus --value "$u")" = 75 ]; then skipped=1; fi
        done
        if [ -n "$failed" ] || [ "$start" != 0 ]; then
          echo "nix-gc-now: failed:''${failed:- nix-gc.service} (journalctl -u <unit>)" >&2
          exit 1
        fi
        if [ -n "$skipped" ]; then
          echo "nix-gc-now: skipped: $(hostname)'s deploy lease is held" >&2
          found=
          for f in /run/lock/deploy-hold-*.who; do
            [ -e "$f" ] || continue
            # A hold can end between the two reads: name it only if its file was still there.
            if systemctl is-active --quiet "$(basename "$f" .who)" && who=$(tr '\n' ' ' <"$f" 2>/dev/null) && [ -n "$who" ]; then
              echo "  held by: $who" >&2
              found=1
            fi
          done
          [ -n "$found" ] || echo "  held by a holder that writes no file (guarded upgrade or agent-deploy)" >&2
          exit 75
        fi
        inv=$(systemctl show -p InvocationID --value nix-gc.service)
        sudo journalctl -o cat _SYSTEMD_INVOCATION_ID="$inv" | grep -F freed || true
      '')
    ];
  };
}
