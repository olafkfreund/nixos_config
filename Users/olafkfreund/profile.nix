{ config
, lib
, pkgs
, osConfig
, ...
}:
let
  inherit (lib) mkDefault optionals;
  userPython3 = pkgs.customPkgs.user-python3.override {
    withOpenrazer = osConfig.hardware.openrazer.enable;
  };
  gnomeProfile = config.desktop.gnome.profile;
in
{
  imports = [
    ../common/default.nix
    ../../home/default.nix
    ../../home/games/steam.nix
    ../../home/media/reddit.nix
    ../../home/applications/voice-input.nix
    ./private.nix
  ];

  # Voice dictation → Groq Whisper-Large-v3 (~200-400 ms, cheap, accurate).
  # API key is decrypted by agenix to /run/agenix/api-groq (mode 0400, owned
  # by this user, via modules/secrets/api-keys.nix). Falls back to the local whisper-server
  # on p620:9300 if you flip back to backend = "local".
  programs.voice-input = {
    backend = "groq";
    apiKeyFile = "/run/agenix/api-groq";
  };

  # Terminal app desktop entries
  programs.k9s.desktopEntry.enable = lib.mkForce true;
  programs.claude-code.desktopEntry.enable = lib.mkForce true;
  programs.neovim.desktopEntry.enable = lib.mkForce true;

  # GNOME desktop environment.
  # desktop.gnome.profile is declared in home/desktop/gnome/host-profile.nix
  # (imported transitively via home/desktop/gnome/default.nix).
  # Per-host stubs set the profile value; this file reads it to gate
  # profile-conditional extension picks.
  desktop.gnome = {
    enable = true;
    theme = {
      enable = true;
      variant = "dark";
    };
    extensions = {
      enable = true;
      # Shared extensions live in home/desktop/gnome/extensions.nix.
      # Only profile-specific additions go here.
      packages = with pkgs.gnomeExtensions;
        optionals (gnomeProfile == "laptop") [
          battery-health-charging
        ];
    };
    apps = {
      enable = true;
      packages = with pkgs; [
        gnome-tweaks
        dconf-editor
      ];
    };
    keybindings.enable = true;
  };

  features = {
    terminals = {
      enable = true;
      alacritty = true;
      foot = true;
      wezterm = true;
      # Kitty was already present on every host; its flag now controls it (#2929).
      kitty = true;
      ghostty = mkDefault false;
      warp = true;
      wave = true;
    };

    editors = {
      enable = true;
      cursor = true;
      neovim = true;
      vscode = true;
      zed = true;
    };

    browsers = {
      enable = true;
      chrome = true;
      firefox = true;
      edge = false;
      brave = false;
      opera = false;
    };

    desktop = {
      enable = true;
      zathura = true;
      # obsidian: p620 enables; razer keeps off (#370 electron-39 breakage)
      obsidian = mkDefault false;
      # flameshot: razer enables; p620 keeps off (Wayland multi-monitor issues)
      flameshot = mkDefault false;
      waylandScreenshots = mkDefault false;
      omareel = true;
      remotedesktop = true;
      evince = true;
      kdeconnect = false;
      slack = true;
    };

    cli = {
      enable = true;
      bat = true;
      direnv = true;
      fzf = true;
      lf = true;
      starship = true;
      yazi = true;
      zoxide = true;
      gh = true;
      markdown = true;
    };

    multiplexers = {
      enable = true;
      tmux = true;
    };

    development = {
      enable = true;
      languages = true;
      workflow = true;
      productivity = true;
      graphify = true;
      agentMcp = true;
      # Unrestricted workers: owner decision (#2812).
      agentMcpClaudeWorker = "bypassPermissions";
      agentMcpCodexWorker = "danger-full-access";
      agentMcpAgyWorker = "bypassPermissions";
    };
  };

  # GitLab: runner disabled by default (battery savings on laptop).
  # p620 stub overrides runner.enable = true.
  development.gitlab = {
    enable = true;
    runner.enable = mkDefault false;
    fluxcd.enable = false;
    ciLocal.enable = true;
  };

  # Proton applications suite (identical across interactive hosts)
  programs.proton = {
    enable = true;
    vpn.enable = true;
    pass.enable = true;
    mail.enable = true;
    authenticator.enable = true;
  };

  # Packages common to all interactive (non-headless) hosts
  programs.herdrSkill.enable = true;
  home.packages = [
    # Antigravity IDE 2.0.1 — Google's rebranded Antigravity Desktop.
    # Local derivation in pkgs/antigravity-ide/. See pkgs/default.nix
    # for the rationale (upstream antigravity-nix is still on 1.x).
    pkgs.customPkgs.antigravity-ide
    # Antigravity Hub — Google's Antigravity desktop launcher (`antigravity-hub`).
    pkgs.customPkgs.antigravity-hub
    # GitHub Copilot desktop app — agent-native desktop experience (Tauri).
    pkgs.customPkgs.github-copilot-app
    # BrowserOS — agentic Chromium fork (AppImage). Packaged in pkgs/browseros
    # rather than via the browseros-ai flake input, which is 9 releases behind.
    pkgs.customPkgs.browseros
    pkgs.customPkgs.kosli-cli
    pkgs.customPkgs.aurynk
    # glab-tui — terminal UI for GitLab on top of the `glab` CLI.
    pkgs.customPkgs.glab-tui
    # obsidian-cli (binary: `notesmd-cli`) — link-aware vault operations.
    # Reading/writing notes needs no tool; this is here for `move`, which
    # rewrites every [[wikilink]], [markdown](link.md) target and #heading
    # anchor pointing at a renamed note across ~2950 files. Paired with the
    # `obsidian` Claude Code skill in home/development/claude-code-skills.
    pkgs.customPkgs.obsidian-cli
    # secret-tool — libsecret's CLI. The gnome-keyring daemon is already
    # running here; only the binary was missing. Omamail (Omarchy mail plugin)
    # stores every OAuth refresh token and IMAP password through it.
    pkgs.libsecret
    # zenity — GTK dialog CLI. SpokenShelf (Omarchy Audiobookshelf plugin)
    # draws its server/credential prompt with it and reports the dependency
    # as missing inside the panel rather than failing loudly.
    pkgs.zenity
    # notebooklm-mcp-cli — unofficial Google NotebookLM client, providing both
    # `nlm` (CLI) and `notebooklm-mcp` (MCP server, 49 tools). Replaced
    # notebooklm-go in #1781: that one was CLI-only, so the notebooks could be
    # driven by hand but not by an agent. Reverse-engineered against an
    # undocumented internal API and pinned to a release, so expect it to break
    # when Google changes that API rather than when we change anything.
    #
    # Auth is your own Google session cookie, extracted from a browser by
    # `nlm auth` into ~/.notebooklm-mcp-cli/ (mode 0700). That path is outside
    # the syncthing folders (modules/services/syncthing.nix covers ~/.claude and
    # ~/.gemini only), so the credential stays on the host that created it and
    # each host is logged in separately. It expires every few weeks and has to
    # be re-extracted per host.
    pkgs.customPkgs.notebooklm-mcp-cli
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
    # seance — GTK/ghostty terminal multiplexer that tracks AI coding agents.
    # Upstream flake input (see flake.nix), exposed by overlays/default.nix.
    #
    # lowPrio: seance vendors a patched ghostty and installs its resources
    # (share/ghostty/themes, terminfo, shell-integration, icons) under the same
    # paths as the real pkgs.ghostty we use as the terminal, so buildEnv fails
    # with "two given paths contain a conflicting subpath". Deprioritising
    # seance keeps the stock ghostty's copies and only drops its duplicates —
    # seance reads its own resources from its store path, not from $HOME.
    (lib.lowPrio pkgs.seance)
    # okena — GPUI (Zed's UI framework) terminal multiplexer: tabs, splits,
    # detachable windows, workspace restore. Local pkg from the release tarball.
    pkgs.customPkgs.okena
    pkgs.wayfarer
    # FlyCrys — GTK4-native Claude Code GUI. Wraps the local `claude`
    # binary (installed via programs.claude-code.enable in home/default.nix).
    pkgs.customPkgs.flycrys

    # The user's python3: the only one in this profile, carrying
    # `google.antigravity` for Gemini agents and `openrazer` for the omarazer
    # Omarchy plugin. See pkgs/default.nix for why both live in one env.
    userPython3
    # Official Proton VPN CLI (binary: `protonvpn`). Drives NetworkManager
    # directly; no daemon or NM plugin of its own. Here for the OmaProton
    # VPN bar widget, whose in-panel installer is a pacman call the Nixarchy
    # shim refuses -- the CLI has to come from the flake instead.
    pkgs.proton-vpn-cli
  ];

  # nixarchy's gitlab/github plugins list a bare pkgs.python3 for their
  # actions.py; a second python in home.packages is a buildEnv collision with
  # user-python3 above. Same interpreter, ours.
  programs.nixarchy.defaultPluginSet = {
    gitlab.packages = lib.mkForce [
      pkgs.glab
      userPython3
      pkgs.xdg-utils
    ];
    github.packages = lib.mkForce [
      pkgs.gh
      userPython3
      pkgs.xdg-utils
    ];
  };

  # Firefox (identical across interactive hosts)
  programs.firefox = {
    enable = true;
    profiles.default = {
      settings = {
        "widget.use-xdg-desktop-portal.file-picker" = 1;
        "media.ffmpeg.vaapi.enabled" = true;
      };
    };
  };
}
