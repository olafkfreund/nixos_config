# The owner's side of features.agentUser (#3677): claude, codex, agy and codex-project run as `agent` through
# agent-as; claude-owner, codex-owner and agy-owner are the explicit escape. The launch set is built in
# modules/security/agent-user.nix.
{ lib, osConfig, ... }:
let
  inherit (osConfig.features.agentUser) launch;
in
{
  config = lib.mkIf (osConfig.features.agentUser.enable or false) {
    # The wrappers win over the guarded packages the profile also holds.
    home.packages = [ (lib.hiPrio launch.wrappers) launch.ownerCmds ];
    # `claude /doctor` checks this path, and ~/.local/bin comes before the profiles on PATH.
    home.file.".local/bin/claude".source = lib.mkForce "${launch.wrappers}/bin/claude";
    # The helper lists files and collects context: it runs as agent, in the agent's clone.
    programs.codex-cli.projectHelper = false;
    home.activation.agentPathCheck = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      ${launch.pathCheck}/bin/agent-path-check
    '';
  };
}
