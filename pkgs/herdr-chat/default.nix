# herdr-chat: a native chat window in herdr-app for Claude Code, Codex and agy (#3801).
# The release tarball, pinned by upstream's SHA256SUMS. herdr-app-sync's add-ons run its own
# installer against the app home, which three of its mods need (home/development/herdr-app.nix).
{ lib, stdenvNoCC, fetchurl, nodejs }:
stdenvNoCC.mkDerivation rec {
  pname = "herdr-chat";
  version = "0.8.0";
  src = fetchurl {
    url = "https://github.com/ChmaraX/herdr-chat/releases/download/v${version}/herdr-chat-${version}.tar.gz";
    hash = "sha256-D+Ho3JJmCLOHndDralhCr+iP3VNagf3G4/g/OJtWdrE=";
  };

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share
    cp -r . $out/share/herdr-chat
    # The shims find their folder with dirname and run `node` from PATH; a chat's terminal lacks the login PATH.
    for f in $out/share/herdr-chat/bin/herdr-chat-host $out/share/herdr-chat/bin/herdr-chat-subagent; do
      substituteInPlace "$f" \
        --replace-fail 'root="$(cd "$(dirname "$self")/.." && pwd)"' "root=$out/share/herdr-chat" \
        --replace-fail '"''${HERDR_CHAT_NODE:-node}"' '"''${HERDR_CHAT_NODE:-${lib.getExe nodejs}}"'
    done
    runHook postInstall
  '';

  passthru.mods = [ "chat" "chat-agents" "chat-menu" "chat-side" "new-chat" ];

  meta = {
    description = "Native agent chat in herdr-app for Claude Code, Codex and agy";
    homepage = "https://github.com/ChmaraX/herdr-chat";
    license = lib.licenses.mit;
  };
}
