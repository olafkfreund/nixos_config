{ config, lib, pkgs, ... }:
let
  dev = config.features.development;
  bin = "${config.home.profileDirectory}/bin";
  codex = if config.programs ? codex-cli then "${config.programs.codex-cli.package}/bin/codex" else "${bin}/codex";
in
{
  config = lib.mkIf (dev.enable && dev.graphify) {
    home.packages = [ pkgs.customPkgs.graphify ];
    programs.git.ignores = [ "graphify-out/" ];

    # Never `exit` in an activation entry: they are concatenated into one script.
    # Codex by store path with the owner's escape: the profile's `codex` runs as `agent` where
    # features.agentUser is on (#3677).
    home.activation.codexGraphifyMcp = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [ -x "${codex}" ] && ! AGENT_GUARD_OWNER=1 AGENT_GUARD_VIA=activation "${codex}" mcp get graphify >/dev/null 2>&1; then
        $DRY_RUN_CMD env AGENT_GUARD_OWNER=1 AGENT_GUARD_VIA=activation "${codex}" mcp add graphify -- "${bin}/graphify-mcp"
      fi
    '';
  };
}
