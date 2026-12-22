{ config
, lib
, ...
}:
let
  inherit (lib) mkIf;
  cfg = config.features.cli;
in
{
  config = mkIf (cfg.enable && cfg.zoxide) {
    programs.zoxide = {
      enable = true;
      enableBashIntegration = true;
      options = [ "--cmd cd" ];
    };

    # Silence the `zoxide doctor` periodic-nag that prints multi-line
    # warnings on every shell invocation when it detects "issues" (newer
    # db version, missing shell hook, etc). Documented escape hatch in
    # zoxide's source: https://github.com/ajeetdsouza/zoxide
    home.sessionVariables._ZO_DOCTOR = "0";
  };
}
