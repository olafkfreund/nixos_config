{ config
, lib
, pkgs
, ...
}:
let
  inherit (lib) mkIf;
  cfg = config.features.editors;
in
{
  config = mkIf (cfg.enable && cfg.cursor) {
    home.packages = with pkgs; [
      code-cursor
    ];
  };
}
