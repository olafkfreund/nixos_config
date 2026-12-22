# Productivity tools: chat apps, file utilities, and a few helper scripts.
{ pkgs
, lib
, config
, osConfig
, ...
}:
let
  inherit (lib) mkIf mkDefault optionalAttrs optionalString;
  # The package itself comes from modules/obsidian, behind the same option.
  inherit (osConfig.features.programs) obsidian;
in
{
  config = mkIf (config.features.development.enable && config.features.development.productivity) {
    home = {
      packages = with pkgs; [
        slack
        discord
        telegram-desktop
        aspell
        ranger
        fzf
        fd
        ripgrep
        bat
        eza
        unzip
        p7zip
        unrar
        wl-clipboard
        asciinema
        jq
        bc
      ];

      shellAliases = {
        r = "ranger";

        # ls itself is configured in shell/bash.nix.
        lsl = "exa -la";
        lt = "exa --tree";
        ll = mkDefault "exa -la";
        tree = mkDefault "exa --tree";

        ff = "fzf";
        fh = "history | fzf";
        fzp = "fzf --preview 'bat --color=always --line-range :50 {}'";
        fzd = "find . -type d | fzf";

        record = "asciinema rec";
        play = "asciinema play";

        batcat = "bat";
        preview = "bat --color=always --line-range :50";

        rg-code = "rg --type-add 'code:*.{js,ts,jsx,tsx,py,go,rs,nix}' --type code";
        rg-docs = "rg --type-add 'docs:*.{md,txt,org,rst}' --type docs";

        fd-code = "fd --extension js --extension ts --extension py --extension go --extension rs --extension nix";
        fd-docs = "fd --extension md --extension txt --extension org";
      };

      sessionVariables = {
        FZF_DEFAULT_COMMAND = mkDefault "fd --type f";
        FZF_CTRL_T_COMMAND = mkDefault "$FZF_DEFAULT_COMMAND";
        FZF_DEFAULT_OPTS = mkDefault "--height 40% --layout=reverse --border";
        EDITOR = mkDefault "nvim";
        VISUAL = mkDefault "nvim";
        # mkDefault: the shell modules may set their own.
        PAGER = mkDefault "bat";
      };

      file = {
        ".local/bin/daily-dashboard" = {
          text = ''
            #!/bin/sh
            # Daily productivity dashboard
            echo "📅 Daily Productivity Dashboard"
            echo "==============================="
            echo

            # Today's date
            echo "📆 Today: $(date '+%A, %B %d, %Y')"
            echo

            # Git status for current directory
            if [ -d .git ]; then
              echo "🔗 Git Status:"
              git status --short
              echo
            fi

            # System info
            echo "💻 System:"
            echo "  Uptime: $(uptime -p)"
            echo "  Load: $(uptime | awk -F'load average:' '{print $2}')"
            echo

            echo "🚀 Have a productive day!"
          '';
          executable = true;
        };

        ".local/bin/productivity-help" = {
          text = ''
            #!/bin/sh
            # Productivity tools help
            echo "🚀 Productivity Tools"
            echo "===================="
            echo

            echo "📝 Available Tools:"
            echo "  fzf           - Fuzzy finder (ff, fh)"
            echo "  ranger        - File manager (r)"
            ${optionalString obsidian ''echo "  obsidian      - Knowledge management"''}
            echo

            echo "📋 Quick Commands:"
            echo "  daily-dashboard - Show productivity overview"
            ${optionalString obsidian ''echo "  quick-note      - Create quick note"''}
            echo "  productivity-help - Show this help"
            echo

            echo "⚡ Productivity Tips:"
            echo "  - Use 'fzf' to quickly find files"
            echo "  - Use 'daily-dashboard' for morning planning"
          '';
          executable = true;
        };
      }
      // optionalAttrs obsidian {
        ".local/bin/quick-note" = {
          text = ''
            #!/bin/sh
            # Quick note creator for Obsidian

            NOTES_DIR="$HOME/Documents/Notes"
            DATE=$(date '+%Y-%m-%d')
            TIME=$(date '+%H:%M')

            # Create notes directory if it doesn't exist
            mkdir -p "$NOTES_DIR"

            # Note filename
            if [ $# -eq 0 ]; then
              FILENAME="$NOTES_DIR/Quick-Note-$DATE-$TIME.md"
            else
              TITLE=$(echo "$*" | tr ' ' '-')
              FILENAME="$NOTES_DIR/$TITLE-$DATE.md"
            fi

            # Create note with template
            cat > "$FILENAME" << EOF
            # Quick Note - $DATE $TIME

            ## Summary

            ## Details

            ## Tags
            #quick-note #$(date '+%Y-%m')

            ## Links

            ---
            Created: $DATE $TIME
            EOF

            echo "📝 Created note: $FILENAME"

            # Open in editor if available
            if command -v nvim >/dev/null 2>&1; then
              nvim "$FILENAME"
            else
              echo "Open with: nvim \"$FILENAME\""
            fi
          '';
          executable = true;
        };
      };
    };
  };
}
