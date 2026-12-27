{ lib
, stdenvNoCC
, fetchFromGitHub
, python3
, android-tools
, scrcpy
, avahi
, systemd
, libnotify
, bash
}:
# OmaDroid (onelegdave/omadroid): Android mirroring from the Omarchy bar via
# scrcpy + adb. Upstream pins every tool to /usr/bin and verifies each path is
# root-owned and not group-writable, so this points it at store paths and lets
# the sticky, root-owned /nix/store directory pass that check.
# Bump against: gh api repos/onelegdave/omadroid/commits --jq '.[0].sha'
let
  bin = pkg: name: "${lib.getBin pkg}/bin/${name}";
  path = lib.makeBinPath [ android-tools systemd libnotify ];
in
stdenvNoCC.mkDerivation {
  pname = "omadroid-plugin";
  version = "0.3.10";

  src = fetchFromGitHub {
    owner = "onelegdave";
    repo = "omadroid";
    rev = "478b65af49fdc3b0e376b2f494b299fe952c3fa1";
    hash = "sha256-T7diB1PJZ5xGuqnGfZ4Opn/3V8Y8ks3FHAnhNi3bIc0=";
  };

  dontBuild = true;

  # kdeconnect-cli, pacman and omarchy-launch-terminal stay on /usr/bin, which
  # does not exist here: KDE Connect is off on these hosts, and the Install
  # buttons would run pacman. Both simply report as unavailable.
  installPhase = ''
    runHook preInstall

    substituteInPlace safe_process.py \
      --replace-fail "STDOUT_LIMIT = 512 * 1024" "TOOLS.update({
        'adb': '${bin android-tools "adb"}',
        'scrcpy': '${bin scrcpy ".scrcpy-wrapped"}',
        'avahi-browse': '${bin avahi "avahi-browse"}',
        'busctl': '${bin systemd "busctl"}',
        'systemctl': '${bin systemd "systemctl"}',
        'systemd-run': '${bin systemd "systemd-run"}',
        'notify-send': '${bin libnotify "notify-send"}',
        'bash': '${bin bash "bash"}',
        'python3': '${bin python3 "python3"}'})
    STDOUT_LIMIT = 512 * 1024" \
      --replace-fail "info.st_mode & (0o022 |" \
        "info.st_mode & ((0o002 if directory and info.st_mode & stat.S_ISVTX else 0o022) |" \
      --replace-fail "path = '/usr/bin/' + target" "path = os.path.dirname(path) + '/' + target" \
      --replace-fail "'PATH': '/usr/bin'" "'PATH': '${path}'" \
      --replace-fail "'ADB': '/usr/bin/adb'" "'ADB': '${bin android-tools "adb"}'" \
      --replace-fail "/usr/share/scrcpy/scrcpy-server" "${scrcpy}/share/scrcpy/scrcpy-server"

    # 0.3.6's manual install hints are pacman commands, which nixarchy's plugin
    # validation rejects; point them at the NixOS configuration instead.
    substituteInPlace Panel.qml \
      --replace-fail '"/usr/bin/python3"' '"${bin python3 "python3"}"' \
      --replace-fail '"PATH": "/usr/bin"' '"PATH": "${path}"' \
      --replace-fail '"sudo pacman -S --needed scrcpy android-tools"' '"Add scrcpy and android-tools to your NixOS configuration"' \
      --replace-fail '"sudo pacman -S --needed kdeconnect"' '"Enable programs.kdeconnect in your NixOS configuration"' \
      --replace-fail '"sudo pacman -S --needed avahi\nsudo systemctl enable --now avahi-daemon.service"' '"Enable services.avahi in your NixOS configuration"' \
      --replace-fail '"sudo pacman -S --needed android-udev"' '"Add android-tools to services.udev.packages in your NixOS configuration"'

    mkdir -p $out
    cp manifest.json Panel.qml phone_mirror.py safe_files.py safe_process.py LICENSE $out/

    runHook postInstall
  '';

  meta = {
    description = "Omarchy bar plugin for mirroring and controlling Android phones";
    homepage = "https://github.com/onelegdave/omadroid";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
