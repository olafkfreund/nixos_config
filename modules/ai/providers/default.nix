{ config
, lib
, ...
}:
let
  inherit (lib) mkOption mkIf mkEnableOption types;
  cfg = config.ai.providers;
in
{
  imports = [
    ./openai.nix
    ./anthropic.nix
    ./gemini.nix
  ];

  options.ai.providers = {
    enable = mkEnableOption "the AI provider packages and their session variables";

    openai = {
      enable = mkEnableOption "OpenAI provider support";
      defaultModel = mkOption {
        type = types.str;
        default = "gpt-4o-mini";
        description = "Default OpenAI model";
      };
    };

    anthropic = {
      enable = mkEnableOption "Anthropic/Claude provider support";
      defaultModel = mkOption {
        type = types.str;
        default = "claude-sonnet-4-6";
        description = "Default Anthropic model";
      };
    };

    gemini = {
      enable = mkEnableOption "Google Gemini provider support";
      defaultModel = mkOption {
        type = types.str;
        default = "gemini-2.5-flash";
        description = "Default Gemini model";
      };
    };
  };

  config = mkIf cfg.enable {
    # Enable individual provider modules based on configuration
    ai.providers = {
      openai.enabled = cfg.openai.enable;
      anthropic.enabled = cfg.anthropic.enable;
      gemini.enabled = cfg.gemini.enable;
    };
  };
}
