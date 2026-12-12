# herdr-plus (#3634): Projects picker and per-repo layouts for herdr, as a local plugin.
# manifest.patch drops the [[build]] steps (they compile or download at install time) and the
# Windows twins; postInstall points the remaining commands at the store binary.
# Bump: update rev, hash and version, set vendorHash to lib.fakeHash, take nix's value.
{ lib
, buildGoModule
, fetchFromGitHub
}:

buildGoModule {
  pname = "herdr-plus";
  version = "0.1.24";

  src = fetchFromGitHub {
    owner = "cloudmanic";
    repo = "herdr-plus";
    rev = "f38df3570bea8f7ca71dc1ba11bce3b123d14402";
    hash = "sha256-mveyFWjwkfhmj5z5Gyrkl+H29rpKJ54fKVHs3WuZ30Y=";
  };

  patches = [ ./manifest.patch ];

  vendorHash = "sha256-im2gPhLarMf1w/8rhxbOe9EhUdvseffukT9tqU4EEXI=";

  env.GOTOOLCHAIN = "local";
  ldflags = [ "-s" "-w" ];
  # TestManifestWindowsCoverage asserts the Windows entries manifest.patch removes; TestIsInsideGitWorkTree fails
  # in the sandbox's build dir.
  checkFlags = [ "-skip=^(TestManifestWindowsCoverage|TestIsInsideGitWorkTree)$" ];

  postInstall = ''
    plugin=$out/share/herdr/plugins/cloudmanic.herdr-plus
    install -Dm444 herdr-plugin.toml $plugin/herdr-plugin.toml
    substituteInPlace $plugin/herdr-plugin.toml --replace-fail '"./bin/herdr-plus"' "\"$out/bin/herdr-plus\""
  '';

  meta = {
    description = "Projects and worktree layouts for herdr";
    homepage = "https://github.com/cloudmanic/herdr-plus";
    license = lib.licenses.mit;
    mainProgram = "herdr-plus";
    platforms = lib.platforms.linux;
  };
}
