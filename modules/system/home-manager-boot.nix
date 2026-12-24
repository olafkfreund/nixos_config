# At boot, login waits for Home Manager. Skip its work when nothing touched the home directory
# since the last clean run of the same generation. Design and limits: spec/2026-12-22-3888-hm-login-delay.md
{ config, lib, pkgs, utils, ... }:
let
  # What a clean run leaves behind: the generation, and the change time and inode of the folder that
  # every activation, from any generation, changes before it touches the home directory.
  before = pkgs.writeShellScript "home-manager-boot-before" ''
    set -u
    PATH=${pkgs.coreutils}/bin
    state=$1 gen=$2 roots=$1/gcroots record=$1/last-complete
    first=
    [ -e "$RUNTIME_DIRECTORY/started" ] || first=1
    touch "$RUNTIME_DIRECTORY/started"
    old=$(cat "$record" 2>/dev/null)
    now=$(printf '%s\n' "$gen"; stat -c '%z %i' "$roots" 2>/dev/null)
    # A started run always invalidates the record, on disk too. Only this may fail the service.
    if [ -d "$state" ]; then
      rm -f "$record" && sync "$state" || exit 1
    fi
    rm -f "$RUNTIME_DIRECTORY/skip"
    if [ -n "$first" ] && [ "$old" = "$now" ] && [ ! -L "$roots/new-home" ] \
      && [ "$(readlink "$roots/current-home")" = "$gen" ]; then
      printf '%s\n' "$INVOCATION_ID" > "$RUNTIME_DIRECTORY/skip"
    fi
    exit 0
  '';
  after = pkgs.writeShellScript "home-manager-boot-after" ''
    set -eu
    PATH=${pkgs.coreutils}/bin
    record=$1/last-complete
    seen=$(stat -c '%z %i' "$1/gcroots")
    # No sync: the record must not reach the disk before the files it vouches for.
    printf '%s\n' "$2" "$seen" > "$record.tmp"
    mv -f "$record.tmp" "$record"
  '';
  check = pkgs.writeText "home-manager-boot-check" ''
    # A run by hand has another invocation ID, or none.
    if [[ -n "''${INVOCATION_ID-}" \
      && "$(${pkgs.coreutils}/bin/cat "''${RUNTIME_DIRECTORY-}/skip" 2>/dev/null)" == "$INVOCATION_ID" ]]; then
      echo "Nothing changed since the last complete activation; skipped at boot"
      exit 0
    fi
  '';
in
{
  home-manager.sharedModules = [
    {
      # At the top of the script: an activation step would run only after Home Manager's own Nix
      # commands, which take about 11 s on a cold boot.
      home.extraBuilderCommands = ''
        [[ "$(head -c 2 $out/activate)" == "#!" ]] || { echo "activate has no #! line" >&2; exit 1; }
        sed -i "1r ${check}" $out/activate
      '';
    }
  ];

  systemd.services = lib.mapAttrs'
    (_: user:
      let
        inherit (user.home) username;
        args = utils.escapeSystemdExecArgs [ "${user.xdg.stateHome}/home-manager" "${user.home.activationPackage}" ];
      in
      lib.nameValuePair "home-manager-${utils.escapeSystemdPath username}" {
        serviceConfig = {
          RuntimeDirectory = "hm-boot-${username}";
          # Kept when the service stops, so that only the first start since boot can skip.
          RuntimeDirectoryPreserve = "yes";
          ExecStartPre = "${before} ${args}";
          ExecStartPost = "-${after} ${args}";
        };
      })
    config.home-manager.users;
}
