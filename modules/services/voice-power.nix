# Oma's speech recognition uses the NVIDIA GPU on AC power and the CPU on battery (#3970).
{ config, lib, pkgs, ... }:
let
  cfg = config.features.voice-power;

  # Runs at build time against a fake adapter and a fake systemctl.
  selfCheck = pkgs.writeText "voice-power-check.sh" ''
    set -euo pipefail
    script=$1
    d=$(mktemp -d)
    pid=
    trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; rm -rf "$d"' EXIT

    cat >"$d/systemctl" <<EOF
    #!$BASH
    [ ! -e "$d/fail" ] || { echo failed >>"$d/log"; exit 1; }
    cat "$d/env" >>"$d/log"
    EOF
    chmod +x "$d/systemctl"
    export VOICE_POWER_AC=$d/ac VOICE_POWER_ENV=$d/env VOICE_POWER_SYSTEMCTL=$d/systemctl VOICE_POWER_INTERVAL=0.05

    battery='VK_DRIVER_FILES=/dev/null'
    ac='# on AC'
    fail() { echo "voice-power check: $1" >&2; cat "$d/log" >&2 || true; exit 1; }
    last() { tail -n 1 "$d/log" 2>/dev/null || true; }
    wait_last() {
      for _ in $(seq 1 200); do
        [ "$(last)" != "$1" ] || return 0
        sleep 0.05
      done
      fail "$2"
    }

    bash "$script" once
    [ "$(cat "$d/env")" = "$ac" ] || fail "an unreadable adapter must count as AC"
    echo 0 >"$d/ac"
    bash "$script" once
    [ "$(cat "$d/env")" = "$battery" ] || fail "battery must hide the GPU"

    bash "$script" &
    pid=$!
    wait_last "$battery" "the first state was not applied"
    echo 1 >"$d/ac"
    wait_last "$ac" "plugging in was not applied"

    echo 0 >"$d/ac"
    echo 1 >"$d/ac"
    sleep 0.5
    [ "$(last)" = "$ac" ] || fail "a quick flip ended in the wrong state"

    touch "$d/fail"
    echo 0 >"$d/ac"
    wait_last failed "the failing restart was not tried"
    rm "$d/fail"
    wait_last "$battery" "a failed restart was not tried again"

    touch "$d/fail"
    echo 1 >"$d/ac"
    wait_last failed "the second failing restart was not tried"
    echo 0 >"$d/ac"
    rm "$d/fail"
    wait_last "$battery" "power returned after a failed restart, but the file kept the other state"
    [ "$(cat "$d/env")" = "$battery" ] || fail "the file and the applied state differ"

    count=$(wc -l <"$d/log")
    sleep 0.5
    [ "$(wc -l <"$d/log")" = "$count" ] || fail "restarted without a change"
    echo "voice-power check: ok"
  '';

  voicePower = pkgs.writeShellApplication {
    name = "voice-power";
    text = ''
      ac_file=''${VOICE_POWER_AC:-/sys/class/power_supply/AC0/online}
      env_file=''${VOICE_POWER_ENV:-$XDG_RUNTIME_DIR/voice-power.env}
      systemctl=''${VOICE_POWER_SYSTEMCTL:-systemctl}
      interval=''${VOICE_POWER_INTERVAL:-30}

      # An unreadable adapter counts as AC. Without a Vulkan driver whisper falls back to its CPU model.
      wanted() {
        if [ "$(cat "$ac_file" 2>/dev/null)" = 0 ]; then
          echo "VK_DRIVER_FILES=/dev/null"
        else
          echo "# on AC"
        fi
      }

      publish() {
        printf '%s\n' "$1" >"$env_file.tmp"
        mv "$env_file.tmp" "$env_file"
      }

      if [ "''${1:-}" = once ]; then
        publish "$(wanted)"
        exit 0
      fi

      # Starts empty, so a restart of this service always brings the voice service back in line.
      applied=
      while true; do
        want=$(wanted)
        if [ "$want" != "$applied" ]; then
          publish "$want"
          if "$systemctl" --user try-restart omarchy-voice.service; then
            applied=$want
          else
            applied= # try again, even if the power flips back first
          fi
        fi
        sleep "$interval"
      done
    '';

    checkPhase = ''
      runHook preCheck
      ${pkgs.stdenv.shellDryRun} "$target"
      ${lib.getExe pkgs.shellcheck-minimal} "$target"
      ${pkgs.runtimeShell} ${selfCheck} "$target"
      runHook postCheck
    '';
  };
in
{
  options.features.voice-power.enable =
    lib.mkEnableOption "switching Oma's speech recognition to the CPU on battery";

  config = lib.mkIf cfg.enable {
    systemd.user.services.voice-power = {
      description = "Match Oma's speech recognition to the power source";
      wantedBy = [ "graphical-session.target" ];
      partOf = [ "graphical-session.target" ];
      before = [ "omarchy-voice.service" ];
      unitConfig.ConditionUser = "olafkfreund";
      path = [ config.systemd.package ];
      serviceConfig = {
        ExecStartPre = "${lib.getExe voicePower} once";
        ExecStart = lib.getExe voicePower;
        Restart = "on-failure";
        RestartSec = 5;
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        # "true" would also hide /run/user, which holds the env file and the user bus.
        ProtectHome = "read-only";
        ReadWritePaths = [ "%t" ];
        RestrictAddressFamilies = [ "AF_UNIX" ];
      };
    };
  };
}
