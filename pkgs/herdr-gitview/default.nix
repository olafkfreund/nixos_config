# herdr-gitview: git changes pane for the Herdr app (#3557). Its app-install reads herdr-app/ from --source.
{ lib, rustPlatform, fetchFromGitHub, pkg-config, oniguruma }:
rustPlatform.buildRustPackage rec {
  pname = "herdr-gitview";
  version = "0.7.0";
  src = fetchFromGitHub {
    owner = "ChmaraX";
    repo = "herdr-gitview";
    rev = "v${version}";
    hash = "sha256-px5VLqi8Yd+RsW4sd2LxiDcgSWq2TULEEFmqj8lO76o=";
  };
  cargoHash = "sha256-NwS3MBvscpTZJWZDHkzzvfUlj9uzEzQSxWLCLc2bfhc=";
  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ oniguruma ];
  env.RUSTONIG_SYSTEM_LIBONIG = 1; # the bundled onig build fails in the sandbox
  doCheck = false; # its tests drive a real Herdr app
  postInstall = ''
    mkdir -p $out/share/herdr-gitview
    cp -r herdr-app $out/share/herdr-gitview/
  '';
  meta = {
    description = "Git changes view for the Herdr app";
    homepage = "https://github.com/ChmaraX/herdr-gitview";
    license = lib.licenses.mit;
    mainProgram = "herdr-gitview";
  };
}
