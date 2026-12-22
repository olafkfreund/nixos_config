{ pkgs, lib, osConfig, ... }: {
  home.packages = [
    # slack
    pkgs.teams-for-linux
    pkgs.birdtray
    # pkgs.discord
    # obsidian
    pkgs.postgresql
    pkgs.caprine-bin
    # pkgs.element-desktop  # Disabled: depends on insecure jitsi-meet package (CVE-2024-45191, CVE-2024-45192, CVE-2024-45193)
    pkgs.imagemagick
    # pkgs.fractal
    pkgs.vesktop # Re-enabled: upstream build fixed in nixpkgs
    # pkgs.telegram-desktop
    # wasistlos removed upstream (unmaintained); karere is in p620/razer
    # system packages instead, so no replacement needed here.
    # pkgs.ferdium  # Removed: no longer needed
    pkgs.libcamera
  ];
  xdg = {
    mime.enable = true;

    # Home Manager also symlinks the deprecated copy at
    # ~/.local/share/applications/mimeapps.list. Omarchy writes web-app handler
    # associations there when a PWA is installed, and a read-only store symlink
    # makes those writes fail silently. Leave that path unmanaged; the
    # XDG-spec location (~/.config/mimeapps.list) stays declarative below.
    dataFile."applications/mimeapps.list".enable = false;

    mimeApps = {
      enable = true;
      defaultApplications = {
        "text/html" = "google-chrome.desktop";
        "x-scheme-handler/http" = "google-chrome.desktop";
        "x-scheme-handler/https" = "google-chrome.desktop";
        "x-scheme-handler/about" = "google-chrome.desktop";
        "x-scheme-handler/unknown" = "google-chrome.desktop";
      };
    };
    desktopEntries = {
      obsidian = lib.mkIf osConfig.features.programs.obsidian {
        name = "Obsidian :)";
        # Fix for gpu issues
        exec = "obsidian --disable-gpu %u";
        categories = [ "Office" ];
        comment = "Knowledge base";
        icon = "obsidian";
        mimeType = [ "x-scheme-handler/obsidian" ];
        type = "Application";
      };
      firefox = {
        name = "Firefox";
        exec = "firefox %U";
        categories = [ "Network" ];
        comment = "Web Browser";
        icon = "firefox";
        mimeType = [ "text/html" "x-scheme-handler/http" "x-scheme-handler/https" ];
        type = "Application";
      };

      google-chrome = {
        name = "google-chrome";
        exec = "google-chrome-stable %U";
        categories = [ "Network" ];
        comment = "Web Browser";
        icon = "google-chrome";
        mimeType = [ "x-scheme-handler/http" "x-scheme-handler/https" ];
        type = "Application";
      };
    };
  };
}
