{ config
, lib
, pkgs
, ...
}:
let
  inherit (lib) mkIf;
  cfg = config.features.development;
in
{
  config = mkIf (cfg.enable && cfg.precommit) {
    environment.systemPackages = with pkgs; [
      # Pre-commit framework
      pre-commit

      # Shell script formatting and linting
      shellcheck
      shfmt

      # Markdown linting
      markdownlint-cli

      # Lua formatting
      stylua

      # TOML formatting
      taplo

      # YAML linting
      yamllint

      # Python formatting and linting (modern, fast)
      ruff

      # Spell checking for code
      typos

      # GitHub Actions linting
      actionlint

      # JSON formatting (jq is usually available, but ensure it)
      jq

      # General purpose formatter (kept for edge cases)
      prettier
    ];

    # Enable git system-wide configuration for pre-commit
    programs.git.enable = true;

    # Create helpful aliases for pre-commit management
    environment.shellAliases = {
      pc-install = "pre-commit install";
      pc-run = "pre-commit run --all-files";
      pc-update = "pre-commit autoupdate";
      pc-clean = "pre-commit clean";
    };
  };
}
