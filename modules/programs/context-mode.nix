# context-mode for Claude Code (#3683): the plugin from a Nix-built package, with its upgrade and purge tools denied.
# The guard hook for its code-running tools is in claude-code-managed.nix; Codex is in home/development/codex-cli.nix.
{ config, lib, pkgs, ... }:
let
  pkg = pkgs.customPkgs.context-mode;
  tool = name: "mcp__plugin_context-mode_context-mode__${name}";
in
{
  config = lib.mkIf config.features.ai.contextMode {
    modules.programs.claude-code-managed.settings = {
      extraKnownMarketplaces.context-mode.source = {
        source = "directory";
        path = "${pkg}/lib/context-mode";
      };
      enabledPlugins."context-mode@context-mode" = true;
      permissions.deny = map tool [ "ctx_upgrade" "ctx_purge" ];
    };
  };
}
