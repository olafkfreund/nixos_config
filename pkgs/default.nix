{ pkgs, ... }: {
  # Define your custom packages here
  linkedin-mcp = pkgs.callPackage ./linkedin-mcp { };
  obsidian-mcp = pkgs.callPackage ./obsidian-mcp { nodejs = pkgs.nodejs_24; };
  obsidian-mcp-rest = pkgs.callPackage ./obsidian-mcp-rest { nodejs = pkgs.nodejs_24; };
  browser-mcp = pkgs.callPackage ./browser-mcp { nodejs = pkgs.nodejs_24; };
  plex-mcp-server = pkgs.callPackage ./plex-mcp-server { };
  arr-suite-mcp = pkgs.callPackage ./arr-suite-mcp { };
  audiobookbay-automated = pkgs.callPackage ./audiobookbay-automated { };
  m4b-tool = pkgs.callPackage ./m4b-tool { };
  audiobook-mcp = pkgs.callPackage ./audiobook-mcp { };
  ollama-mcp = pkgs.callPackage ./ollama-mcp { };
  # No leiden extra: graspologic pulls future, which is broken on py3.14.
  graphify = pkgs.graphify.overridePythonAttrs (o: {
    dependencies = o.dependencies ++ o.optional-dependencies.mcp ++ o.optional-dependencies.pdf;
  });

  # media-bot — Telegram bot front-end for the *arr stack on p510.
  # Hybrid menu commands + local-LLM (Ollama) natural-language fallback.
  # Spec: docs/plans/2026-05-30-media-bot-design.md.
  media-bot = pkgs.callPackage ./media-bot { };
  mpris-album-art = pkgs.callPackage ./mpris-album-art { };
  weather-popup = pkgs.callPackage ./weather-popup { };
  tmux-ccm = pkgs.callPackage ./tmux-ccm { };
  nix-format = pkgs.callPackage ./nix-format { };
  # gemini-cli removed in #560 (replaced by pkgs.customPkgs.antigravity-cli)
  # Claude Desktop - native Linux build from k3d3/claude-desktop-linux-flake (see flake.nix overlay)
  claude-desktop = pkgs.claude-desktop-linux;
  kosli-cli = pkgs.callPackage ./kosli-cli { };

  # Override awscli2 to disable failing tests
  awscli2 = pkgs.awscli2.overrideAttrs (_oldAttrs: {
    doCheck = false; # Disable tests - 44 tests failing in wizard/test_app.py
  });

  # COSMIC applets
  cosmic-ext-applet-tailscale = pkgs.callPackage ./cosmic-applets/tailscale { };
  cosmic-ext-applet-next-meeting = pkgs.callPackage ./cosmic-applets/next-meeting { };

  aurynk = pkgs.callPackage ./aurynk { };

  # GitLab TUI — terminal UI on top of the `glab` CLI (rcieri/glab-tui).
  glab-tui = pkgs.callPackage ./glab-tui { };

  # Omareel screen recorder for Omarchy (Hyprland capture-exclusion plugin off).
  omareel = pkgs.callPackage ./omareel { };

  # Omgato CLI daemons (Stream Deck, Key Lights, Cam Link) for the Omarchy plugin.
  omgato = pkgs.callPackage ./omgato { };

  # OmaDroid: Android phone mirroring (scrcpy/adb) from the Omarchy bar.
  omadroid = pkgs.callPackage ./omadroid { };

  # Altscape: Alt+Tab window switcher for the Omarchy shell (#2503).
  altscape = pkgs.callPackage ./altscape { };
  # Exposé: window overview for the Omarchy shell (#2723).
  expose-plugin = pkgs.callPackage ./expose-plugin { };
  hello-lock = pkgs.callPackage ./hello-lock { };
  # Omaoutlook: Microsoft Outlook web in an Omarchy-themed window (#2602).
  omaoutlook = pkgs.callPackage ./omaoutlook { omateams = throw "omaoutlook needs omateams; see hosts/common/nixos/omarchy-omaoutlook.nix"; };

  # notebooklm-mcp-cli — unofficial CLI *and* MCP server for Google NotebookLM.
  # Replaced notebooklm-go (#1781), which was CLI-only: the MCP server is what
  # makes the notebooks reachable as agent tools. Reverse-engineered and pinned
  # to a release on upstream's own advice; it breaks when Google changes its
  # internal API. See the derivation for where the session cookie lives, why it
  # is not agenix'd, and why it must stay outside the syncthing folders.
  notebooklm-mcp-cli = pkgs.callPackage ./notebooklm-mcp-cli { };

  # Claude Code native binary (alternative to npm-based package)
  claude-code-native = pkgs.callPackage ./claude-code-native { };
  claude-code-mods = pkgs.callPackage ./claude-code-mods { };
  context-mode = pkgs.callPackage ./context-mode { }; # #3683

  # Antigravity IDE (2.0.1+) — Google's rebranded Antigravity Desktop.
  # Standalone derivation in pkgs/antigravity-ide/ because upstream
  # jacopone/antigravity-nix is still on 1.x and 2.0.x changed everything
  # (URL, layout, binary location, product name). Pinned to 2.0.4-6381998…
  antigravity-ide = pkgs.callPackage ./antigravity-ide/package.nix { };

  # Antigravity Hub — Google's Antigravity desktop launcher (`antigravity-hub`).
  # Separate product line from the IDE, still on the original GCS bucket.
  # Version/hash tracked via Hy4ri/antigravity-flake (see /update-antigravity).
  antigravity-hub = pkgs.callPackage ./antigravity-hub { };

  # Antigravity CLI (agy) — Gemini CLI's successor per Google's
  # 2026-05-20 transition. Single Go binary fetched from Google's manifest
  # URL. Replaces the npm-based gemini-cli package we used until #560.
  antigravity-cli = pkgs.callPackage ./antigravity-cli { };

  # The `python3` on the user's PATH. It is the only python3 in the user
  # profile, so anything that shells out to a bare `python3` gets this env:
  #   - google.antigravity — the Antigravity SDK's platform-specific PyPI
  #     wheel (binary runtime bundled inside; cannot build from source),
  #     see pkgs/google-antigravity-py/.
  #   - openrazer — the omarazer Omarchy plugin's QML runs
  #     `python3 scripts/razer_devices.py` with no path of its own, so the
  #     library has to be here. Do not shadow this env with a narrower
  #     python3 on ~/.local/bin: that is what broke it twice (#b41e8a1).
  #   - dbus-next — SpokenShelf (Omarchy Audiobookshelf plugin) runs its
  #     `mpris.py` bridge with a bare `python3` the same way, and without the
  #     library the plugin loses media-key and desktop media control only,
  #     silently. Same reasoning as openrazer: the plugin has no path of its own.
  #   - pillow — omapager (Omarchy notification daemon) decodes sender images
  #     and website icons with it; without it those fall back to theme icons.
  # withOpenrazer = false on hosts without Razer hardware: openrazer propagates
  # openrazer-daemon, whose D-Bus-activated user unit fails there (#2523).
  user-python3 = pkgs.callPackage
    ({ lib, python3, withOpenrazer ? true }:
      python3.withPackages (ps: [
        (ps.callPackage ./google-antigravity-py { })
      ] ++ lib.optional withOpenrazer ps.openrazer ++ [
        ps.dbus-next
        ps.pillow
      ]))
    { };

  # GitHub Copilot desktop app — agent-native desktop experience from the
  # public github/app release repo (Tauri AppImage). Bump via the latest
  # github/app release tag (see header comment in the derivation).
  github-copilot-app = pkgs.callPackage ./github-copilot-app { };

  # BrowserOS — agentic Chromium fork distributed as an AppImage. Packaged
  # here rather than through the third-party browseros-ai flake, which pins
  # 0.41.0 and drops %U from the desktop entry.
  browseros = pkgs.callPackage ./browseros { };

  # okena — GPUI-based native terminal multiplexer (contember/okena).
  okena = pkgs.callPackage ./okena { };

  # herdr-core (hc) — headless server for Herdr terminals and agents.
  herdr-core = pkgs.callPackage ./herdr-core { };

  # herdr-app — native Herdr desktop app, wrapped to use herdr-core.
  herdr-app = pkgs.callPackage ./herdr-app { inherit (pkgs.customPkgs) herdr-core herdr-app-sync hc-core-ensure; };
  herdr-app-sync = pkgs.callPackage ./herdr-app-sync { };
  hc-core-ensure = pkgs.callPackage ./hc-core-ensure { inherit (pkgs.customPkgs) herdr-core; };
  herdr-agent-plans = pkgs.callPackage ./herdr-agent-plans { };
  herdr-github = pkgs.callPackage ./herdr-github { };
  herdr-plus = pkgs.callPackage ./herdr-plus { };
  herdr-powertools = pkgs.callPackage ./herdr-powertools { };
  herdr-chat = pkgs.callPackage ./herdr-chat { };
  herdr-gitview = pkgs.callPackage ./herdr-gitview { };
  herdr-web-browser = pkgs.callPackage ./herdr-web-browser { codexNote = ../home/development/agent-rules/herdr-web-browser.md; };
  herdr-nvim = pkgs.callPackage ./herdr-nvim { };
  markdown-reader = pkgs.callPackage ./markdown-reader { };

  # FlyCrys — GTK4-native GUI for Claude Code (Rust). Not in nixpkgs yet;
  # custom buildRustPackage derivation. Wraps the local `claude` binary.
  flycrys = pkgs.callPackage ./flycrys { };

  # tmux-expose — Rust binary providing a Mission Control-style session
  # switcher inside tmux. Wired into home/shell/tmux/default.nix via a
  # display-popup bind-key (M-e by default).
  tmux-expose = pkgs.callPackage ./tmux-expose { };

  # tmux-palette — Raycast-style command palette for tmux. Bun + TypeScript.
  # Wired via two bind-keys in home/shell/tmux/default.nix: M-Space for the
  # general commands palette, M-a for the AI launcher (Claude Code +
  # Gemini CLI). The AI palette JSON is declared in the tmux module too.
  tmux-palette = pkgs.callPackage ./tmux-palette { };

  # rmux — Universal Rust terminal multiplexer with typed SDK. Runs
  # alongside tmux (separate daemon, different socket). Primarily added
  # for agent-orchestration scripting via rmux-sdk; for interactive
  # multiplexing tmux still owns the ergonomics here.
  rmux = pkgs.callPackage ./rmux { };

  # obsidian-cli — link-aware vault operations (rename updates every
  # [[wikilink]] pointing at the note). Installs as `notesmd-cli`; upstream
  # renamed the binary but kept the repo name. Not in nixpkgs.
  obsidian-cli = pkgs.callPackage ./obsidian-cli { };

  # agent-bus-mcp — shared Matrix room for coding agents, as MCP tools.
  # Consumed only by modules/services/agent-bus-mcp.nix.
  agent-bus-mcp = pkgs.callPackage ./agent-bus-mcp { };

  # agent-say — spoken turn summaries; modules/programs/agent-voice.nix overrides
  # omarchyVoice with the real package.
  agent-say = pkgs.callPackage ./agent-say { omarchyVoice = null; };

  # claude-swarm-reaper — reaps orphaned and idle Claude Code swarm tmux servers.
  claude-swarm-reaper = pkgs.callPackage ./claude-swarm-reaper { };

  # herdr-claude-teams — Claude agent teams as herdr panes (fork + ownership patch).
  herdr-claude-teams = pkgs.callPackage ./herdr-claude-teams { };

  # Note: gnome-ext-* packages are NOT registered here. They're exposed
  # at top-level pkgs.* via overlays/custom-packages.nix so that home
  # configs can reference them with `with pkgs;` (matching the rudra /
  # otp-keys / etc. pattern). Adding them here would expose them at
  # pkgs.customPkgs.gnome-ext-* which is a different namespace.
}
