# Herdr on every host that runs it: the TUI, the desktop app with its mods, and hc (#3601).
{ pkgs, ... }: {
  programs.herdrSkill.enable = true;
  home.packages = [
    # herdr — TUI "agent multiplexer": run multiple AI coding agents in one
    # terminal workspace (tmux/zellij-style). From github:ogulcancelik/herdr.
    pkgs.herdr
    # Herdr desktop app (spaces, tabs, panes); drives herdr-core.
    pkgs.customPkgs.herdr-app
    # hc — headless herdr-core server and CLI for agents (#2861).
    pkgs.customPkgs.herdr-core
    # Bun is here for herdr's plugins, not for our own JS work: collie (the
    # phone/PWA agent console) builds its binary with bun and refuses to install
    # without it — "no collie binary at …/bin/collie, and bun is not installed
    # to build one". Installed copies only kept working because the version
    # already on disk still shipped a prebuilt binary, so without this the
    # plugin is frozen at whatever commit that was.
    pkgs.bun
  ];
}
