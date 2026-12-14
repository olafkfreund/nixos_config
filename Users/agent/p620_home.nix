# Home Manager profile of the `agent` user on p620 (#3677): the coding agents and their tools only.
# No desktop, syncthing or mail. Home Manager sets home.username and homeDirectory from users.users.agent.
{ pkgs, ... }: {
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
  ];

  home.stateVersion = "26.05";
  stylix.targets.river.enable = false; # no river session; avoids the renamed-option warning (#3699)

  programs.claude-code = {
    enable = true;
    package = pkgs.claude-code-native;
  };
  programs.claude-code-skills.enable = true;
  programs.claude-code-commands.enable = true;
  programs.git.enable = true;

  features.development = {
    enable = true;
    agentMcp = true;
    # Unrestricted workers: owner decision (#2812); inside the agent account they reach only its own files.
    agentMcpClaudeWorker = "bypassPermissions";
    agentMcpCodexWorker = "danger-full-access";
    agentMcpAgyWorker = "bypassPermissions";
  };
}
