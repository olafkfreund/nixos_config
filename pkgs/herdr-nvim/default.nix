# herdr-nvim: Neovim panes for the Herdr app (#3557). share/herdr-nvim is laid out like the release bundle,
# because app-install finds lua/, plugin/ and herdr-app/ above its own binary.
{ lib, rustPlatform, fetchFromGitHub, pkg-config, fontconfig, libgit2 }:
rustPlatform.buildRustPackage rec {
  pname = "herdr-nvim";
  version = "1.4.0";
  src = fetchFromGitHub {
    owner = "ChmaraX";
    repo = "herdr-nvim";
    rev = "v${version}";
    hash = "sha256-4eRxcgtLqN2F6e0E0USrKikc8wE2BjLNJl2hK/t8wUU=";
  };
  cargoHash = "sha256-1j8rQdubUs6Jnd2xKNM1KaaNBCE++q3jDT3na/l+QrM=";
  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ fontconfig libgit2 ];
  doCheck = false; # its tests drive a real Herdr app
  postInstall = ''
    b=$out/share/herdr-nvim
    mkdir -p $b/bin $b/herdr-app
    mv $out/bin/herdr-nvim $out/bin/herdr-nvim-launch $b/bin/
    ln -s $b/bin/herdr-nvim $out/bin/herdr-nvim
    cp -r lua plugin $b/
    cp -r herdr-app/install.sh herdr-app/keys.json herdr-app/mods $b/herdr-app/
  '';
  meta = {
    description = "Neovim panes for the Herdr app";
    homepage = "https://github.com/ChmaraX/herdr-nvim";
    license = lib.licenses.mit;
    mainProgram = "herdr-nvim";
  };
}
