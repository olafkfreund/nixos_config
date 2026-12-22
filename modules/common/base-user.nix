{ lib
, pkgs
, username ? "olafkfreund"
, ...
}:
let inherit (lib) mkDefault; in {
  users.users.${username} = {
    isNormalUser = true;
    description = mkDefault "Olaf K-Freund";
    extraGroups = [ "wheel" "video" "scanner" "lp" ];
    shell = mkDefault pkgs.bashInteractive; # mkDefault so host configs can override
    # vim deliberately not here: it would collide with the
    # programs.neovim.{viAlias,vimAlias} symlinks in home-manager-path
    # (nixpkgs#451).
    packages = with pkgs; [ wally-cli ];

    # NOTE: the Odin dashboard metrics-collector key used to live here, which
    # gave that Kubernetes pod passwordless-sudo (wheel) access and spawned a
    # zsh login per scrape — a tight reconnect loop hard-froze p510 (2026-07-08).
    # It now lives on the dedicated unprivileged `metrics` user; see
    # modules/common/metrics-user.nix.
  };

  # Common shell setup.
  #
  # Bash is the login shell, with flyline (a Rust builtin that replaces
  # readline) and starship on top; see home/shell/bash.nix.
  users.defaultUserShell = pkgs.bashInteractive;
  environment.shells = [ pkgs.bashInteractive ];
  programs.bash.completion.enable = true;

  # Common environment variables
  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
    NH_FLAKE = "/home/${username}/.config/nixos";
  };
}
