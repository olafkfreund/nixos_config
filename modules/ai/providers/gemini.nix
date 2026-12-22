{ config
, lib
, pkgs
, ...
}:
let
  inherit (lib) mkOption mkIf types;
  cfg = config.ai.providers.gemini;
in
{
  options.ai.providers.gemini = {
    enabled = mkOption {
      type = types.bool;
      default = false;
      description = "Internal option set by main providers module";
    };
  };

  config = mkIf cfg.enabled {
    # Enhanced Google Gemini tools
    environment.systemPackages = with pkgs; [
      # Custom Gemini CLI from the existing configuration
      # Temporarily disabled - npm deps hash issue
      # agy

      # Tools that support Gemini API
      # aichat REMOVED due to extremely slow pyrate-limiter build dependency (2+ hours)
    ];

    # Gemini-specific environment setup
    environment.sessionVariables = {
      GEMINI_API_KEY_FILE = "/run/secrets/api-gemini";
      GEMINI_MODEL_DEFAULT = config.ai.providers.gemini.defaultModel;
    };
  };
}
