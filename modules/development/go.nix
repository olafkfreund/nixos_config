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
  config = mkIf (cfg.enable && cfg.go) {
    environment.systemPackages =
      [
        pkgs.go
        pkgs.gopls
        pkgs.gore
        pkgs.go-task
      ];
  };
}
