# Home Manager profile of the `agent` user on p620 (#3677): the coding agents and their tools only.
# No desktop, syncthing or mail. Home Manager sets home.username and homeDirectory from users.users.agent.
{ pkgs, ... }:
let
  # gh with the agent's token, read at run time, so it is never in the store.
  ghToken = pkgs.writeShellScriptBin "gh" ''
    GH_TOKEN=$(cat /run/agenix/agent-github-token) || exit 1
    export GH_TOKEN
    exec ${pkgs.gh}/bin/gh "$@"
  '';
in
{
  imports = [
    ../common/features.nix # option declarations only
    ../../home/development/codex-cli.nix
    ../../home/development/agent-run.nix
    ../../home/development/agent-mcp.nix
    ../../home/development/agent-rules.nix
    ../../home/development/claude-code-skills
    ../../home/development/claude-code-commands
    ../../home/development/claude-code-lsp.nix
    ../../home/development/claude-code-mcp.nix
    ../../home/development/antigravity-config.nix
    ../../home/development/agent-definitions.nix
    ../../home/development/claude-code-output-styles.nix
    ../../home/development/claude-code-agents.nix
    ../../home/development/nixd.nix
  ];

  home.stateVersion = "26.05";
  stylix.targets.river.enable = false; # no river session; avoids the renamed-option warning (#3699)

  programs.claude-code = {
    enable = true;
    package = pkgs.claude-code-native;
  };
  programs.claude-code-skills.enable = true;
  # nixd-agent, which the Codex MCP entry and the Claude LSP plugin start, on the agent's own clone.
  development.nixd = {
    enable = true;
    flakeDir = "/home/agent/src/nixos_config";
  };
  programs.claude-code-commands.enable = true;
  programs.git = {
    enable = true;
    # #3677 step 6: HTTPS pushes with the token decrypted for the agent, read at run time; github.com only.
    settings.credential."https://github.com".helper =
      "!f() { test \"$1\" = get || exit 0; echo username=x-access-token; echo password=$(cat /run/agenix/agent-github-token); }; f";
  };
  home.packages = [ ghToken ];
  # The agy probe files its issue through the same token.
  programs.antigravityConfig.probeGh = "${ghToken}/bin/gh";

  features.development = {
    enable = true;
    agentMcp = true;
    # Unrestricted workers: owner decision (#2812); inside the agent account they reach only its own files.
    agentMcpClaudeWorker = "bypassPermissions";
    agentMcpCodexWorker = "danger-full-access";
    agentMcpAgyWorker = "bypassPermissions";
  };
}
