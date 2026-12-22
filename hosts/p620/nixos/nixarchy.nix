# Omarchy, vendored for NixOS.
#
# Same settings as razer, and here for the same reasons -- the two machines are
# shaped alike: SDDM greeting, Omarchy the only Hyprland session, and the
# Omarchy theme driving stylix (modules/desktop/stylix-theme.nix).
#
# This host offers exactly two sessions, Omarchy and GNOME. The greetd/
# DankMaterialShell greeter, niri and the DMS sessions this comment used to
# describe are all gone.
{ config
, lib
, inputs
, pkgs
, ...
}:
{
  # nixarchy-apply writes this host's selection to hosts/<hostname>/ when that
  # directory exists, and to the flake root only when it does not. It used to
  # land at the root and this line used to point there; once apply went
  # host-aware the two diverged in silence -- the root file went on building the
  # old selection while everything enabled from the menu was written per-host
  # and read by nobody (#1872, olafkfreund/nixarchy#734). So this path must name
  # the file apply actually writes for THIS host, never the flake root.
  imports = [
    inputs.nixarchy.nixosModules.nixarchy
    ../nixarchy-apps.nix
    ../../common/nixos/omarchy-input.nix
    ../../common/nixos/omarchy-layouts.nix
    ../../common/nixos/omarchy-keys.nix
    ../../common/nixos/bash-devshell-readline.nix
    ../../common/nixos/omarchy-sddm.nix
    ../../common/nixos/omarchy-gog.nix
    ../../common/nixos/omarchy-plugin-browser.nix
    ../../common/nixos/omarchy-meet-binds.nix
    ../../common/nixos/omarchy-voice-pkgs.nix
    ../../common/nixos/omarchy-screenshots.nix
    ../../common/nixos/omarchy-ai-mirror.nix
    ./ai-mirror-ssh-client.nix
    ../../common/nixos/omarchy-portals.nix
    ../../common/nixos/omarchy-nixi-companion.nix
    ../../common/nixos/nixi-fleet.nix
    ../../common/nixos/omarchy-microvm.nix
    ../../common/nixos/omarchy-winvm.nix
    ../../common/nixos/omarchy-omadroid.nix
    ../../common/nixos/omarchy-omapod.nix
    ../../common/nixos/omarchy-expose.nix
    ../../common/nixos/omarchy-omateams.nix
    ../../common/nixos/rusty-teams.nix
    ../../common/nixos/omarchy-gmessages.nix
    ../../common/nixos/omarchy-omaoutlook.nix
    ../../common/nixos/omarchy-govee.nix
    ../../common/nixos/omarchy-pixelbuds.nix
    ../../common/nixos/omarchy-meeting-mode.nix
    ../../common/nixos/omarchy-meetingai.nix
    ../../common/nixos/llm-index.nix
    ../../common/nixos/omarchy-sole-hyprland.nix
    ../../common/nixos/omarchy-stylix-theme.nix
    ../../common/nixos/omarchy-desktop.nix
    ../../../modules/desktop/hyprimate.nix
  ];

  # nixarchy-clone, a test desktop signed in as the owner (olafkfreund/nixarchy#2377).
  home-manager.users.olafkfreund.programs.ai-mirror.testDesktop = {
    enable = true;
  };

  features.hyprimate.enable = true;

  # Phone calls on this host through Nixi's handset (nixoarchy-snowflake#115).
  # p620 first; razer after the live call test passes.
  features.nixiCalls.enable = true;
  # WhatsApp in Nixi (nixoarchy-snowflake#126): the bridge unit, started by Nixi's setting. On p620 and razer.
  home-manager.users.olafkfreund.services.nixi.companion.whatsapp = {
    enable = true;
    package = inputs.nixi-companion.packages.${pkgs.stdenv.hostPlatform.system}.nixi-whatsapp-bridge;
  };

  local.llmIndex.sourcePath = "/mnt/code/Source-home"; # real path; ~/Source is a symlink
  local.llmIndex.steer.enable = true; # identifier Grep → llm-index search (#3671)
  local.llmIndex.privateClient.enable = true;

  # Claude Code is this machine's agent, and saying so here is what pins nixi's
  # ACP adapter. nixarchy only adds claude to `services.nixi.agents` when
  # `appEnabled "claude-code" || defaultAgent == "claude"` (modules/home.nix),
  # and neither held: claude-code is commented out in nixarchy/apps.nix as
  # unfree, and the choice lived only in ~/.config/omarchy/defaults/agent --
  # a file nixi writes at RUNTIME, which no Nix expression reads. So nixi asked
  # for claude and claude was the one agent whose adapter was never wrapped in,
  # giving "claude-agent-acp is not on the system PATH" when the card opened.
  # (The adapter is never on PATH by design; it is baked into nixi-node as
  # NIXI_CLAUDE_ACP_COMMAND.)
  #
  # This costs the unfree claude-code closure even though claude is also
  # installed imperatively at ~/.local/bin/claude -- that copy is invisible to
  # Nix, which is how the two drifted apart in the first place.
  programs.nixarchy.defaultAgent = "claude";

  # With agents running as `agent` (#3677), Nixi's Claude (card and companion) runs as the owner through
  # nixi-claude, a declared exception until #3695 (the adapter in overlays/agent-guard.nix). Codex is not pinned.
  home-manager.users.olafkfreund.services.nixi.agents = lib.mkIf config.features.agentUser.enable
    (lib.mkForce [ "opencode" "claude" ]);
  assertions = [{
    assertion = !config.features.agentUser.enable || !(lib.elem "codex" config.home-manager.users.olafkfreund.services.nixi.agents);
    message = "#3677: Nixi must not pin codex for the owner while agents run as agent.";
  }];


  # The SDDM login screen follows this user's Omarchy theme (#3191, nixarchy#1927).
  programs.nixarchy.greeterThemeUser = "olafkfreund";
  # greetd, nixarchy's default login once Omarchy dropped SDDM, signs this account in.
  programs.nixarchy.user = "olafkfreund";
  # Built at rebuild time, so `nixarchy vm run` skips a ~50 s evaluation (#3887).
  # Only the template in regular use: each one adds to every evaluation of this host.
  programs.nixarchy.vm.prebuild = [ "nixarchy-desktop" ];

  # Omarchroma Icons (nixarchy-omatheme#66): installs Reversal and Yaru and the
  # image helpers; the panel's Icons page turns it on. Removing this reverts it.
  programs.nixarchyThemeEngine.icons.enable = true;

  # ~/.config/hypr/hyprland.lua is home-manager's here, so the seed keeps it and
  # Omarchy's own config is never installed. The Omarchy session entry is what
  # makes that work: it runs Hyprland with --config against Omarchy's file and
  # needs nothing of ours, so both desktops coexist.
  #
  # Plymouth is left alone deliberately: nixarchy only mkDefaults its own
  # splash, so stylix keeps this machine on 'stylix' with no mkForce needed.

  # QtMultimedia for Omarchy shell plugins that want a camera preview
  # (io.github.kristoferlund.webcam). quickshell's wrapper injects only
  # qtdeclarative and qtwayland, so `import QtMultimedia` fails with "module is
  # not installed" and the plugin's whole Panel.qml refuses to load -- the bar
  # icon appears and clicking it does nothing.
  #
  # The wrapper *prefixes* NIXPKGS_QT6_QML_IMPORT_PATH rather than setting it,
  # so a value set here is preserved and searched. systemPackages is what puts
  # the multimedia backend under /run/current-system/sw/lib/qt-6/plugins, which
  # QT_PLUGIN_PATH already covers; only the QML path needs saying out loud.
  # psmisc is here for `fuser`, which Omarchy shell plugins call to find who
  # holds a lock or a device -- omachord's routine runner needs it and nothing
  # else in the closure pulls psmisc in, so the plugin fails at runtime rather
  # than at install with a message about a missing binary.
  environment.systemPackages = [ pkgs.qt6.qtmultimedia pkgs.psmisc ];
  environment.sessionVariables.NIXPKGS_QT6_QML_IMPORT_PATH =
    "${pkgs.qt6.qtmultimedia}/lib/qt-6/qml";

  home-manager.users.olafkfreund = {
    imports = [
      # nixarchy-voice arrives through nixarchy now (it became a transitive
      # input of it), and nixarchy's home-manager module already pulls the
      # voice module in. Importing it here as well declares
      # `programs.omarchy-voice.enable` a second time and the whole host stops
      # evaluating. Re-add the explicit import only if nixarchy drops it again.
      inputs.nixarchy.homeManagerModules.nixarchy
    ];

    # nixi's optional integrations, from its own module rather than the 0.9
    # install.py copies they replace: the coaching watcher (at most one tip a
    # day, nothing leaves the machine) and the Omarchy hooks (a one-time
    # first-boot welcome, and a manual refresh after `omarchy update`).
    services.nixi = {
      watcher.enable = true;
      omarchyHooks.enable = true;
    };

    # Oma: speech to speech against the OpenAI Realtime API, driving Hyprland.
    #
    # The microphone starts off and only the toggle key opens it. While it is
    # open, room audio streams continuously to OpenAI; toggling off stops the
    # recorder rather than capturing and discarding.
    #
    # Set up on razer first and copied here unchanged. The one setting that is
    # a guess for this machine is barge_in, below.
    programs.omarchy-voice = {
      enable = true;

      # The key itself rather than a KEY=value file, which is what agenix
      # decrypts to. Read at start-up, so rotating it is a restart of the user
      # service and not a rebuild.
      apiKeyFile = config.age.secrets."api-openai".path;

      # The cloud voice. Optional in the strongest sense: unreadable is a
      # warning, not a failure, and the local Piper voice carries on.
      elevenLabsKeyFile = config.age.secrets."api-elevenlabs".path;

      settings = {
        # Spoken status lines, in the local piper voice. Not the voice she
        # answers in: that is [realtime] voice, which arrives from OpenAI as
        # audio and never passes through piper.
        mouth.speak = true;

        # Off, which is right for speakers and merely cautious for headphones.
        # With it on and a speaker as the output, her own voice crosses the
        # room into the microphone, the server reads it as a new user turn and
        # cancels her reply mid-word: she never finishes a sentence. That was
        # measured on razer. This machine's audio was not checked, so it stays
        # off until `omarchy-voice doctor` says what the devices here are.
        ears.barge_in = false;

        # Start a session by saying her name, rather than reaching for the key.
        #
        # This keeps a microphone open locally whenever listening is *not* on,
        # which is the thing being chosen here. Nothing reaches OpenAI until
        # the word is heard: the audio goes to whisper.cpp on this CPU, and
        # only once somebody actually speaks -- a silent room is never
        # transcribed at all, let alone uploaded.
        #
        # It is also what makes leaving listening switched on unnecessary,
        # which was the expensive habit: streamed room audio bills at the same
        # rate whether anyone is talking or not.
        #
        # Short names get misheard. Check `omarchy-voice log` for the
        # `wake ignored '...'` lines and add whatever spelling keeps coming
        # back as a second word -- "oma ohma" -- rather than arguing with the
        # transcriber about how it hears a name.
        # Wake word OFF. Not because it did not work -- it did -- but because
        # of what it costs while nobody is talking: the listener transcribes
        # every sound near the microphone to find out whether it was her name,
        # and on this desk that was whisper sitting at 150-370% CPU whenever
        # anything was playing. SUPER + M costs nothing at all until pressed.
        #
        # Set it back to "oma" if hands-free is worth a core; the machinery is
        # all still here and tested.
        ears.wake_word = "";

        # Speak through ElevenLabs, with Piper underneath.
        #
        # Tarquin, "Posh & English RP" -- a voice-library voice, which needs a
        # paid plan: on free it is refused with "Free users cannot use library
        # voices via the API" and every reply silently falls back to Piper. If
        # the plan ever lapses that is exactly what happens, and the log says
        # so rather than going quiet.
        #
        # The premade British voices work on any tier if you want one:
        # Alice (clear, neutral)  Xb7hH8MSUJpSbSDYk0k2
        # Lily  (warmer)          pFZP5JQG7iQjIQuC4Bku
        elevenlabs.enabled = true;
        elevenlabs.voice_id = "7cOBG34AiHrAzs842Rdi";

        # The offline rung of the brain ladder. Claude Code answers whenever
        # api.anthropic.com is reachable; when it is not, this is what answers
        # instead, and a local endpoint is not asked for an API key.
        #
        # qwen3:14b rather than a coder model on purpose -- the planner asks
        # for function calls, and qwen2.5-coder:14b returned the JSON as prose
        # instead of calling anything. Measured, not assumed.
        openai.base_url = "http://localhost:11434/v1";
        openai.planner_model = "qwen3:14b";

        # Full control by voice: the shell tool and hl.dsp.exec are on. The
        # deny list (sudo, rm -rf, dd, ssh, git push, nix gc) and the confirm
        # list (shutdown, reboot, nixos-rebuild) still apply to every command.
        hands.allow_shell = true;

        # One TIMING line per turn in the session log: phase durations only,
        # never what was said. On to collect the before/after numbers for
        # nixarchy-voice #135 (streamed ElevenLabs) and #136 (resident Piper);
        # read them back with `tools/timing_report.py`.
        hands.trace_timings = true;

        # ssh allowed by voice. Drops the built-in `ssh` deny rule by name
        # (#109) and keeps every other built-in rule, including ones added
        # upstream later, such as #100's secret-path rules. This replaced a
        # hand-copied 16-rule list (`deny_patterns_replace`), which froze this
        # host out of every default added after it was written.
        hands.deny_patterns_remove = [ "ssh" ];

        # A screenshot -> click -> check loop through ai-mirror spends a round
        # per step; 12 ran out halfway through a dialog.
        openai.max_turns = 40;
      };

      # Not the upstream SUPER + SHIFT + V. On razer all three V slots were
      # taken; this machine was not checked, so confirm with
      # `hyprctl binds -j` before trusting it.
      #
      # The module writes this to ~/.config/hypr/voice-binds.lua now rather
      # than printing it as a warning to paste. bindings.lua still has to load
      # it, with `pcall(require, "hypr.voice-binds")` -- activation says so
      # while that line is missing, and stops saying it once it is there.
      keybinding = "SUPER + M";
    };
  };

  local.omarchy.keys = {
    workProfile = "Profile 4";
    calendarCommand = "omarchy-launch-or-focus \"chrome-kjbdgfilnfhdoflbpgamdcdgpehopbep-Profile_4\" 'google-chrome-stable --profile-directory=\"Profile 4\" --app-id=kjbdgfilnfhdoflbpgamdcdgpehopbep'";
    fragments = [ "hypr.meetingai-binds" ];
    extra = [
      { key = "SUPER + CTRL + ALT + G"; description = "Govee lights"; action = "omarchy-shell shell toggle olafkfreund.govee '{}'"; }
    ];
    external = [
      { key = "SUPER + ALT + M"; description = "Meeting AI overlay"; }
      { key = "SUPER + ALT + T"; description = "Meeting AI: start recording"; }
      { key = "SUPER + ALT + SHIFT + T"; description = "Meeting AI: stop recording"; }
      { key = "SUPER + ALT + SHIFT + N"; description = "Meeting AI: toggle microphone"; }
      { key = "SUPER + ALT + Y"; description = "Meeting AI: toggle system audio"; }
      { key = "SUPER + ALT + SHIFT + P"; description = "Meeting AI: screenshot"; }
    ];
  };
}
