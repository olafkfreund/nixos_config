{ config
, lib
, pkgs
, ...
}:
let
  inherit (lib) mkOption mkIf types;
  cfg = config.ai.providers.openai;
in
{
  options.ai.providers.openai = {
    enabled = mkOption {
      type = types.bool;
      default = false;
      description = "Internal option set by main providers module";
    };
  };

  config = mkIf cfg.enabled {
    # Enhanced OpenAI tools and configuration
    environment.systemPackages = with pkgs; [
      # Core OpenAI tools
      openai-whisper
      # shell-gpt REMOVED due to dependency conflict with openai>=2.0.0
      # Enhanced CLI tools
      tgpt
      # aichat REMOVED due to extremely slow pyrate-limiter build dependency (2+ hours)
    ];

    # OpenAI-specific environment setup
    environment.sessionVariables = {
      OPENAI_API_KEY_FILE = "/run/secrets/api-openai";
      OPENAI_MODEL_DEFAULT = config.ai.providers.openai.defaultModel;
    };
  };
}
