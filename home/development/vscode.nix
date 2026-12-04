{ config
, lib
, pkgs
, osConfig ? null
, ...
}:
let
  inherit (lib) mkIf;
  cfg = config.features.editors;
  wakapiOn = osConfig != null && (osConfig.features.wakapi.enable or false);

  # Stylix's theming and our own keys both land in programs.vscode userSettings.
  # Rendered to a store file so the activation script can merge them into a
  # MUTABLE settings.json (Stylix/we *add*, but never own the file — the Factory
  # extension and the user can still write to it).
  declarativeSettingsFile =
    (pkgs.formats.json { }).generate "vscode-settings.json"
      config.programs.vscode.profiles.default.userSettings;
in
{
  # Default-on: VS Code stays installed unless the editors group is enabled
  # without it (the old editor.vscode.enable defaulted to true, #2934).
  config = mkIf (!cfg.enable || cfg.vscode) {
    # Stop Home Manager (and therefore Stylix) from owning settings.json as a
    # read-only store symlink. The activation script below renders the same
    # declarative settings into a mutable, hand-editable file instead.
    home.file."${config.xdg.configHome}/Code/User/settings.json".enable = lib.mkForce false;

    home = {
      packages = with pkgs; [
        # alejandra, deadnix and statix are system-wide via modules/pkgs.
        hadolint # Dockerfile linter
        hadolint-sarif # Convert hadolint diagnostics to SARIF format
        icu # Required for .NET globalization support (MCP servers)
      ];

      sessionVariables = {
        ELECTRON_OZONE_PLATFORM_HINT = "auto";
        GDK_BACKEND = "wayland";
        # Network stability enhancements
        DISABLE_REQUEST_THROTTLING = "1";
        ELECTRON_FORCE_WINDOW_MENU_BAR = "1";
        # Increase connection pools and timeouts
        CHROME_NET_TCP_SOCKET_CONNECT_TIMEOUT_MS = "60000";
        CHROME_NET_TCP_SOCKET_CONNECT_ATTEMPT_DELAY_MS = "2000";
      };

      # Clean up backup files BEFORE Home Manager checks for conflicts
      activation.vscodeCleanup = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
        # Remove any existing backup files that would cause conflicts
        rm -f "$HOME/.config/Code/User/settings.json.backup"
        rm -f "$HOME/.config/Code/User/settings.json.hm-backup"
        rm -f "$HOME/.config/Code/User/mcp.json.backup"
        rm -f "$HOME/.config/Code/User/mcp.json.hm-backup"
        rm -f "$HOME/.claude/settings.json.backup"
        rm -f "$HOME/.claude/settings.json.hm-backup"
      '';

      # Keep settings.json MUTABLE (Factory extension + user can write it) while
      # merging in our declarative keys (Stylix theming + factory.cfactoryUrl) on
      # every switch. Existing keys the extension wrote (e.g. cfactoryToken) are
      # preserved; declarative keys win on conflict.
      activation.vscodeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        SETTINGS_DIR="$HOME/.config/Code/User"
        SETTINGS_FILE="$SETTINGS_DIR/settings.json"
        MCP_FILE="$SETTINGS_DIR/mcp.json"
        DECLARATIVE_SETTINGS="${declarativeSettingsFile}"
        MCP_TEMPLATE_FILE="${./vscode-mcp-template.json}"

        mkdir -p "$SETTINGS_DIR"

        # Drop any leftover Home Manager symlink / backups so the file is writable.
        rm -f "$SETTINGS_DIR/settings.json.backup" "$SETTINGS_DIR/settings.json.hm-backup"
        [ -L "$SETTINGS_FILE" ] && rm "$SETTINGS_FILE"

        if [ ! -f "$SETTINGS_FILE" ]; then
          install -m 644 "$DECLARATIVE_SETTINGS" "$SETTINGS_FILE"
          echo "✅ VS Code settings.json initialized (mutable)."
        elif MERGED=$(${pkgs.jq}/bin/jq -s '.[0] * .[1]' "$SETTINGS_FILE" "$DECLARATIVE_SETTINGS" 2>/dev/null); then
          printf '%s\n' "$MERGED" > "$SETTINGS_FILE"
          chmod 644 "$SETTINGS_FILE"
          echo "✅ VS Code settings.json updated (declarative keys merged, edits preserved)."
        else
          echo "⚠️  settings.json is not valid JSON; left untouched."
        fi

        [ -L "$MCP_FILE" ] && rm "$MCP_FILE"
        if [ ! -f "$MCP_FILE" ]; then
          cp "$MCP_TEMPLATE_FILE" "$MCP_FILE"
          chmod 644 "$MCP_FILE"
          echo "✅ VS Code mcp.json initialized (mutable)."
        fi
      '';
    };

    programs.vscode = {
      enable = true;
      package = pkgs.vscode-fhs;

      # Enable mutable extensions and settings
      mutableExtensionsDir = true;

      # Use the new profiles structure (fixes deprecation warning)
      # NOTE: We intentionally do NOT define any settings here
      # Settings are managed by our activation script to remain mutable
      profiles.default = {
        extensions = with pkgs.vscode-extensions; [
          # Core Nix development (critical for our workflow)
          bbenoist.nix
          kamadorueda.alejandra
          mkhl.direnv
          jnoortheen.nix-ide
          arrterian.nix-env-selector

          # Essential development tools
          github.copilot
          github.copilot-chat
          eamodio.gitlens
          rust-lang.rust-analyzer
          # ms-python.python  # Temporarily disabled due to pygls compatibility issue
          # ms-python.vscode-pylance  # Temporarily disabled due to pygls dependency
          golang.go
        ]
        ++ lib.optional wakapiOn wakatime.vscode-wakatime;

        # settings.json is a Stylix-owned store symlink (theming/fonts), so it
        # cannot be edited by hand. Persistent keys go here and merge with
        # Stylix's userSettings.
        userSettings = {
          "factory.cfactoryUrl" = "https://cfactory.freundcloud.org.uk";
        };
      };
    };

    # Set up XDG file associations for VSCode
    xdg.mimeApps = {
      enable = true;
      associations.added = {
        "text/plain" = [ "code.desktop" ];
        "text/markdown" = [ "code.desktop" ];
        "application/json" = [ "code.desktop" ];
        "application/x-yaml" = [ "code.desktop" ];
        "text/x-python" = [ "code.desktop" ];
        "text/x-csrc" = [ "code.desktop" ];
        "text/x-c++src" = [ "code.desktop" ];
        "text/x-chdr" = [ "code.desktop" ];
        "text/x-c++hdr" = [ "code.desktop" ];
        "text/x-shellscript" = [ "code.desktop" ];
        "text/html" = [ "code.desktop" ];
        "text/css" = [ "code.desktop" ];
        "text/javascript" = [ "code.desktop" ];
      };
    };

    # Custom VSCode desktop entry with Wayland optimizations
    xdg.desktopEntries.code = {
      name = "Visual Studio Code";
      exec = "code --ozone-platform=wayland --enable-features=UseOzonePlatform,WaylandWindowDecorations %F";
      categories = [ "Development" "IDE" ];
      comment = "Code Editing. Optimized for Wayland.";
      icon = "code";
      mimeType = [
        "text/plain"
        "text/markdown"
        "application/json"
        "application/x-yaml"
        "text/x-python"
        "text/x-csrc"
        "text/x-c++src"
        "text/x-chdr"
        "text/x-c++hdr"
        "text/x-shellscript"
        "text/html"
        "text/css"
        "text/javascript"
      ];
      type = "Application";
    };
  };
}
