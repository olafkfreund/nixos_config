# herdr-powertools: herdr-app mods from Power Tools, the chosen 18 with five patches (#3626).
# Installed by herdr-app-sync from home/development/herdr-app.nix; nothing is downloaded at run time.
{ lib, stdenv, stdenvNoCC, fetchFromGitHub, nodejs, runtimeShell }:
let
  # mod name -> upstream package folder; spotify-mini and quick-actions are left out (#3626 spec, B2).
  mods = {
    file-editor = "file-editor";
    editor-links = "file-editor";
    go-to-file = "go-to-file";
    project-search = "project-search";
    git-panel = "git-panel";
    git-diff = "git-diff";
    file-explorer = "file-explorer";
    agent-usage = "agent-usage";
    machine-stats = "machine-stats";
    spaces-sidebar = "spaces-sidebar";
    mark-agents-unread = "mark-agents-unread";
    back-and-forward = "back-and-forward";
    powertools-settings = "powertools-settings";
    side-names = "hide-names";
    tabs-names = "hide-names";
    pane-names = "hide-names";
    toast-names = "hide-names";
    hide-names = "hide-names";
  };
in
stdenvNoCC.mkDerivation {
  pname = "herdr-powertools";
  version = "0-unstable-2026-12-11";

  src = fetchFromGitHub {
    owner = "stefanoginella";
    repo = "herdr-powertools";
    rev = "5053881d746e0cf05414cbe162ebe280b667313d";
    hash = "sha256-xKc4pYb0DNVGk77A0tPqzAvAnqlksmDF5lcFU7gG/7U=";
  };

  patches = [
    ./codex-login.patch # P1: the commit writer's codex call is ChatGPT login only
    ./preview-csp.patch # P2: the HTML preview serves pages static, without project scripts
    ./usage-local.patch # P3: usage is collected on this machine only, no devcontainers
    ./layout-excluded.patch # P4: the layout names no left-out mod
    ./gpu-on-battery.patch # P5: machine-stats does not wake the GPU on battery (#3982)
  ];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    out_dir=$out/share/herdr-powertools
    mkdir -p $out_dir/mods $out_dir/layouts
    ${lib.concatStrings (lib.mapAttrsToList (name: pkg: ''
      cp -r packages/${pkg}/mods/${name} $out_dir/mods/${name}
    '') mods)}
    cp layouts/herdr-powertools.json $out_dir/layouts/
    cp keys.windows.json $out_dir/
    runHook postInstall
  '';

  doCheck = true;
  nativeCheckInputs = [ nodejs ];
  checkPhase = ''
    runHook preCheck
    node --test packages/machine-stats/mods/machine-stats/*.test.mjs
  '' + lib.optionalString stdenv.hostPlatform.isLinux ''
    MOD=$PWD/packages/machine-stats/mods/machine-stats SHELL_PATH=${runtimeShell} node --test ${./gpu-on-battery.test.mjs}
  '' + ''
    runHook postCheck
  '';

  passthru.mods = lib.attrNames mods;

  meta = {
    description = "Power Tools mods for herdr-app (editor, search, git, explorer, usage, sidebar)";
    homepage = "https://github.com/stefanoginella/herdr-powertools";
    license = lib.licenses.asl20;
    platforms = lib.platforms.all;
  };
}
