# herdr-github (#3625): pull requests in a herdr TUI popup and a herdr-app mod.
# Built here instead of upstream's runtime `go build` or release download.
# share/herdr-github keeps the plugin manifest and app mod unpatched; herdr.nix
# and herdr-app.nix patch their own copies.
# Bump: update version and hash, set vendorHash to lib.fakeHash, take nix's value.
{ lib
, buildGoModule
, fetchFromGitHub
, makeWrapper
, git
, gh
, procps
, xdg-utils
}:

buildGoModule rec {
  pname = "herdr-github";
  version = "0.11.0";

  src = fetchFromGitHub {
    owner = "mrolafsson";
    repo = "herdr-github";
    tag = "v${version}";
    hash = "sha256-CHG3dGpEuDWlpT77n/7M7GJQ8pVNRPp3E3mmlhwbkaM=";
  };

  # F2 (upstream review): jobs get an env allow-list, not every variable in systemd-run argv.
  patches = [ ./jobcmd-env.patch ];

  vendorHash = "sha256-g5JZ0ZU3/JgXt/nWtGnTJwShNBae4Vck/B6qll1dY+E=";

  ldflags = [ "-s" "-w" ];

  nativeBuildInputs = [ makeWrapper ];
  # Upstream's tests run git init, commit, push and clone.
  nativeCheckInputs = [ git ];
  checkFlags = [ "-v" ];

  postInstall = ''
    wrapProgram $out/bin/herdr-github \
      --prefix PATH : ${lib.makeBinPath [ gh git procps xdg-utils ]}
    mkdir -p $out/share/herdr-github
    cp herdr-plugin.toml $out/share/herdr-github/
    cp -r app $out/share/herdr-github/app
  '';

  meta = {
    description = "GitHub pull requests in herdr and herdr-app";
    homepage = "https://github.com/mrolafsson/herdr-github";
    license = lib.licenses.mit;
    mainProgram = "herdr-github";
    platforms = lib.platforms.linux;
  };
}
