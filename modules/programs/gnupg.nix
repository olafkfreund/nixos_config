{ config
, lib
, pkgs
, ...
}:
let
  inherit (lib) mkIf;
  cfg = config.features.security;
in
{
  config = mkIf (cfg.enable && cfg.gnupg) {
    programs.gnupg.agent = {
      enable = true;
      enableSSHSupport = true;
      # The restricted socket a test VM signs through; the key stays on this host.
      enableExtraSocket = true;
    };
    environment.systemPackages = [
      pkgs.gpg-tui
      pkgs.gpgme
      pkgs.gnupg
    ];
  };
}
