{ lib, ... }:
let inherit (lib) mkEnableOption mkOption types; in {
  options.features = {
    terminals = {
      enable = mkEnableOption "Enable terminal emulators";
      alacritty = mkEnableOption "Enable Alacritty terminal";
      foot = mkEnableOption "Enable Foot terminal";
      wezterm = mkEnableOption "Enable Wezterm terminal";
      kitty = mkEnableOption "Enable Kitty terminal";
      ghostty = mkEnableOption "Enable Ghostty terminal";
      warp = mkEnableOption "Enable Warp terminal";
      wave = mkEnableOption "Enable Wave terminal";
    };

    editors = {
      enable = mkEnableOption "Enable editors";
      cursor = mkEnableOption "Enable Cursor editor";
      neovim = mkEnableOption "Enable Neovim editor";
      vscode = mkEnableOption "Enable VS Code editor";
      zed = mkEnableOption "Enable Zed editor";
    };

    browsers = {
      enable = mkEnableOption "Enable browsers";
      chrome = mkEnableOption "Enable Chrome browser";
      firefox = mkEnableOption "Enable Firefox browser";
      edge = mkEnableOption "Enable Edge browser";
      brave = mkEnableOption "Enable Brave browser";
      opera = mkEnableOption "Enable Opera browser";
    };

    desktop = {
      enable = mkEnableOption "Enable desktop applications";
      zathura = mkEnableOption "Enable Zathura PDF reader";
      obsidian = mkEnableOption "Enable Obsidian notes";
      flameshot = mkEnableOption "Enable Flameshot screenshots (X11/limited Wayland)";
      waylandScreenshots = mkEnableOption "Enable native Wayland screenshots (grim + swappy)";
      omareel = mkEnableOption "Enable Omareel screen recording";
      remotedesktop = mkEnableOption "Enable Remote Desktop";

      # Communication and media
      evince = mkEnableOption "Enable Evince document viewer";
      kdeconnect = mkEnableOption "Enable KDE Connect";
      slack = mkEnableOption "Enable Slack";
      aerion = mkEnableOption "Enable Aerion email client";
    };

    cli = {
      enable = mkEnableOption "Enable CLI tools";
      bat = mkEnableOption "Enable bat (cat alternative)";
      direnv = mkEnableOption "Enable direnv";
      fzf = mkEnableOption "Enable fzf fuzzy finder";
      lf = mkEnableOption "Enable lf file manager";
      starship = mkEnableOption "Enable starship prompt";
      yazi = mkEnableOption "Enable Yazi file manager";
      zoxide = mkEnableOption "Enable zoxide directory jumper";
      gh = mkEnableOption "Enable GitHub CLI";
      markdown = mkEnableOption "Enable markdown tools";
    };

    multiplexers = {
      enable = mkEnableOption "Enable terminal multiplexers";
      tmux = mkEnableOption "Enable Tmux";
    };

    development = {
      enable = mkEnableOption "Enable development environment";
      languages = mkEnableOption "Enable language support and tooling";
      workflow = mkEnableOption "Enable development workflow tools";
      productivity = mkEnableOption "Enable project management and productivity";
      graphify = mkEnableOption "graphify knowledge-graph CLI, skill and MCP (#3122)";
      agentMcp = mkEnableOption "agent-mcp: cross-agent runs for Claude Code, Codex and agy (#3316)";
      agentMcpClaudeWorker = mkOption {
        type = types.enum [ "acceptEdits" "bypassPermissions" ];
        default = "acceptEdits";
        description = "Permission mode of agent-mcp's Claude Code workers; acceptEdits denies MCP tool calls, so children lose llm-index.";
      };
      agentMcpCodexWorker = mkOption {
        type = types.enum [ "workspace-write" "danger-full-access" ];
        default = "workspace-write";
        description = "Sandbox of agent-mcp's Codex workers";
      };
      agentMcpAgyWorker = mkOption {
        type = types.enum [ "acceptEdits" "bypassPermissions" ];
        default = "acceptEdits";
        description = "Permission mode of agent-mcp's agy workers";
      };
    };
  };
}
