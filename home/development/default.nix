# Enhanced Development Environment
# Complete development workflow with unified language support and productivity tools
{ pkgs, ... }: {
  imports = [
    # Editor configurations (enhanced)
    ./vscode.nix
    ./nvim.nix
    ./cursor-code.nix
    ./zed-editor.nix
    ./wakatime.nix # WakaTime clients, only where features.wakapi is on (#3425)

    # Development utilities
    ./distrobox.nix
    ./nixd.nix

    # AI-powered development tools
    ./codex-cli.nix
    ./graphify.nix
    ./agent-run.nix
    ./agent-mcp.nix # cross-agent MCP server and its config (#3316)
    ./agent-rules.nix # Global AGENTS.md for Codex + Antigravity (#1832)
    ./claude-desktop
    ./claude-powerline.nix
    ./claude-code-skills
    ./claude-code-commands
    ./herdr.nix # herdr agent-multiplexer config (p620 + razer)
    ./herdr-app.nix # herdr-app mods, layout and keys via herdr-app-sync (#2978)

    # Version control and CI/CD
    ./gitlab/default.nix

    # Core language support and tooling
    ./languages.nix
    ./npm-prefix.nix # writable npm/npx global prefix (nodejs-slim has no lib/)

    # LSP servers for Claude Code and other editors
    ./lsp-servers.nix
    ./claude-code-lsp.nix
    ./claude-code-mcp.nix # Claude Code MCP server configuration
    ./antigravity-config.nix # Declarative Antigravity rules + MCP sync
    ./agent-definitions.nix # .claude/agents rendered for agy and Codex (#3267)
    ./claude-code-output-styles.nix # Declarative Claude Code output styles
    ./claude-code-agents.nix # Declarative agent curation (hide irrelevant agents)

    # Development workflow enhancements (conflicts resolved)
    ./workflow.nix
    ./productivity.nix

    # Agent skills management (vercel-labs/skills CLI)
    ./skills-cli.nix
  ];

  # Always-on declarative skill: claude-code-mastery from borghei/Claude-Skills.
  # Symlinks into ~/.claude/skills/, complementing the ~18 imperatively
  # installed catalogues already there.
  programs.claude-code-skills.enable = true;
  programs.claude-code-commands.enable = true;

  # tuios — terminal-based window manager (tmux/zellij-adjacent). Bound here
  # rather than in Users/olafkfreund/profile.nix so it also reaches p510, which
  # imports this module via Users/common/imports.nix but not profile.nix.
  home.packages = [ pkgs.tuios ];
}
