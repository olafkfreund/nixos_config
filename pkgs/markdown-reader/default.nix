# markdown-reader: terminal Markdown reader that draws Mermaid as Unicode, used by
# the herdr-app Markdown mods (#3506).
{ lib, rustPlatform, fetchFromGitHub }:
rustPlatform.buildRustPackage rec {
  pname = "markdown-reader";
  version = "1.36.0";

  src = fetchFromGitHub {
    owner = "leboiko";
    repo = "markdown-reader";
    rev = "v${version}";
    hash = "sha256-v6wwqCYeH+vOGbxbYX+mpV9Z/XmepP+twGg1x9VWzvw=";
  };

  # No network at view time: upstream checks crates.io daily by default.
  patches = [ ./no-update-check.patch ];

  cargoHash = "sha256-IAjYyAWGNREuXkNpQqW1I+dKft/AaB5PzoCMRp1h898=";

  # The workspace also holds mermaid-text, which would build its own binary.
  cargoBuildFlags = [ "--package" "markdown-tui-explorer" ];
  cargoTestFlags = [ "--workspace" ];

  meta = {
    description = "Terminal Markdown reader with Mermaid rendering";
    homepage = "https://github.com/leboiko/markdown-reader";
    license = lib.licenses.mit;
    mainProgram = "markdown-reader";
    platforms = lib.platforms.unix;
  };
}
