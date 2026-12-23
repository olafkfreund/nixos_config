# rusty-teams: a native Microsoft Teams chat client (GPUI), next to omateams (#3678).
# Sign-in runs through the default browser, headless; tokens stay in memory.
# A /nix/store binary never installs or updates itself; the variable also stops
# its release checks. Update with `nix flake update rusty-teams`.
{ inputs, pkgs, ... }:
let
  # Upstream sets this to "" on Linux, and rustc refuses that when the licence
  # step asks cargo about the macOS target. Drop once upstream leaves it unset.
  upstream = inputs.rusty-teams.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
    postInstall = "unset MACOSX_DEPLOYMENT_TARGET\n" + (old.postInstall or "");
  });
  rusty-teams = pkgs.symlinkJoin {
    name = "rusty-teams-${upstream.version}";
    paths = [ upstream ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = "wrapProgram $out/bin/teams --set RUSTY_TEAMS_DISABLE_UPDATES 1";
    meta = upstream.meta // { mainProgram = "teams"; };
  };
in
{
  home-manager.users.olafkfreund.home.packages = [ rusty-teams ];
}
