{ config
, lib
, pkgs
, ...
}:
let
  inherit (lib) mkIf;
  cfg = config.features.development;

  # Import the copilot-cli package derivation
  copilot-cli = pkgs.callPackage ../../home/development/copilot-cli { };
in
{
  config = mkIf (cfg.enable && cfg.copilot-cli) {
    environment.systemPackages = [ copilot-cli ];

    # Add shell aliases for convenience
    programs.bash.shellAliases = {
      "??" = "copilot";
      "gh?" = "gh copilot";
      "git?" = "gh copilot suggest -t git";
      "shell?" = "gh copilot suggest -t shell";
    };
  };
}
