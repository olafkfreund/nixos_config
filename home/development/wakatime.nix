# WakaTime clients for the local Wakapi (#3425), only where features.wakapi is on.
# ~/.wakatime.cfg is owner-written: the API key must not reach the store.
{ lib
, pkgs
, osConfig ? null
, ...
}:
let
  wakapiOn = osConfig != null && (osConfig.features.wakapi.enable or false);
in
{
  config = lib.mkIf wakapiOn {
    home.packages = [ pkgs.wakatime-cli ];

    # LazyVim owns the plugin list and installs this; Nix does not.
    home.file.".config/nvim/lua/plugins/wakatime.lua".text = ''
      return { { "wakatime/vim-wakatime", lazy = false } }
    '';
  };
}
