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

    aggressiveCleanup = mkOption {
      type = types.bool;
      default = false;
      description = "Enable aggressive cleanup removing all old generations";
    };
  };

  config = mkIf cfg.enable {
    # Systemd services configuration
    systemd = {
      services = {
        # Enhanced garbage collection with logging
        nix-gc = {
          path = [ config.nix.package ];
          serviceConfig = {
            # Add logging for garbage collection
            StandardOutput = "journal+console";
            StandardError = "journal+console";
          };

          # Post-GC status report
          postStop = ''
            LOG_FILE="/var/log/nix-gc/summary.log"
            mkdir -p "$(dirname "$LOG_FILE")"

            {
              echo "==== Garbage Collection Report ===="
              echo "Date: $(date)"
              echo ""
              echo "Disk Usage:"
              df -h /nix/store | tail -1
              echo ""
              echo "System Generations:"
              nix-env --list-generations --profile /nix/var/nix/profiles/system | tail -10
              echo "===================================="
            } | tee -a "$LOG_FILE"
          '';
        };

        # Weekly generation cleanup (keep only recent generations)
        nix-generation-cleanup = mkIf (!cfg.aggressiveCleanup) {
          description = "Clean up old NixOS generations";
          before = [ "nix-gc.service" ];
          # `after` is ordering ONLY — without this the unit has no timer and
          # nothing pulling it in, so it never ran. That is why p620 reached 73
          # system generations despite --delete-older-than 14d: the age rule
          # cannot bound COUNT when the host is deployed several times a day,
          # and the count-based cleanup that was supposed to catch it was
          # never started. Bind it to the GC timer's target.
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
            ReadWritePaths = [ "/nix/var/nix/profiles" "/var/log/nix-gc" "/run/lock" ];
            # PROFILE and LOG_DIR are set only by the test (#3772); the unit sets neither.
            ExecStart = pkgs.writeShellScript "nix-generation-cleanup" ''
              set -euo pipefail
              PROFILE=''${PROFILE:-/nix/var/nix/profiles/system}
              LOG_FILE=''${LOG_DIR:-/var/log/nix-gc}/generation-cleanup.log
              mkdir -p "$(dirname "$LOG_FILE")"
              exec > >(tee -a "$LOG_FILE") 2>&1

              echo "[$(date)] Keeping the last ${toString cfg.keepGenerations} generations up to the current one"
              # +N also keeps generations newer than the current one (after a rollback).
              # Not under a deploy: take the deploy lease, or skip this run without failing (#3784).
              ${pkgs.util-linux}/bin/flock -n -E 75 /run/lock/nixos-deploy.lock \
                nix-env --profile "$PROFILE" --delete-generations +${toString cfg.keepGenerations} || rc=$?
              if [ "''${rc:-0}" = 75 ]; then echo "[$(date)] deploy lease held; skipping this run"; exit 75; fi
              [ "''${rc:-0}" = 0 ] || exit "$rc"
              echo "[$(date)] Generation cleanup completed"
            '';
          };
        };
      };

      # Create log directories
      tmpfiles.rules = [
        "d /var/log/nix-gc 0755 root root -"
      ];
    };

    # Add garbage collection monitoring script
    environment.systemPackages = [
      (pkgs.writeShellScriptBin "nix-gc-status" ''
        #!/bin/bash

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

      (pkgs.writeShellScriptBin "nix-gc-now" ''
        #!/bin/bash

        echo "Running garbage collection now..."
        sudo systemctl start nix-gc.service
        echo "Checking status..."
        sleep 2
        sudo systemctl status nix-gc.service
      '')
    ];
  };
}
