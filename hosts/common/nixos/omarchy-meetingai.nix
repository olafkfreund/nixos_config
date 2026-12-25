# nixarchy-meetingai: meeting copilot. A user daemon records and transcribes
# calls with Parakeet in-process (or Deepgram), answers questions with the AI
# subscriptions (Claude, Antigravity, OpenCode, Codex) or Ollama, and writes
# notes; the Omarchy shell plugin nixarchy.meetingai is its overlay and bar
# widget. Ollama Cloud and Deepgram read the agenix secrets api-ollama and
# api-deepgram. The echo-cancelled mic needs one PipeWire restart (or login).
#
# One-time step per machine (shell.json is user-owned):
#   omarchy plugin enable nixarchy.meetingai --section right
{ inputs, pkgs, ... }:
{
  # Find a past meeting from the Omarchy menu (nixarchy-meetingai #139).
  programs.nixarchy.menu.extraEntries.meetings = {
    icon = "󰍩";
    label = "Meetings";
    description = "Find a past meeting";
    action = "nixarchy-meetingai-menu";
  };

  # The module writes and binds these keys; `external` declares them for the checks.
  local.omarchy.keys = {
    fragments = [ "hypr.meetingai-binds" ];
    external = [
      { key = "SUPER + ALT + M"; description = "Meeting AI overlay"; }
      { key = "SUPER + ALT + T"; description = "Meeting AI: start recording"; }
      { key = "SUPER + ALT + SHIFT + T"; description = "Meeting AI: stop recording"; }
      { key = "SUPER + ALT + SHIFT + N"; description = "Meeting AI: toggle microphone"; }
      { key = "SUPER + ALT + Y"; description = "Meeting AI: toggle system audio"; }
      { key = "SUPER + ALT + SHIFT + P"; description = "Meeting AI: screenshot"; }
    ];
  };

  home-manager.users.olafkfreund = {
    imports = [ inputs.nixarchy-meetingai.homeManagerModules.default ];
    programs.nixarchy-meetingai = {
      enable = true;
      # Opt out of cargoSetupHook's forced system libs (zstd-sys); see overlays/upstream-fixes.nix.
      package = inputs.nixarchy-meetingai.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs {
        dontCargoUseSystemLibs = true;
      };
      ollamaCloud.keyFile = "/run/agenix/api-ollama";
      deepgram.keyFile = "/run/agenix/api-deepgram";
      # Each finished meeting is written here as Markdown (notes, transcript,
      # screenshots, interview documents); plain files in the Obsidian vault.
      settings.exportFolder = "/home/olafkfreund/Documents/Nexus/30 Meetings";
      # Off by owner's choice, so the overlay can be screenshotted (nixarchy-meetingai #144).
      # It is then also visible to others when the monitor is shared.
      layerRules.noScreenShare = false;
      # The defaults collide with Omgato, Nixi, Omarchy's scratchpad and Music (#2714).
      keybindings = {
        overlay = "SUPER + ALT + M";
        record = "SUPER + ALT + T";
        stop = "SUPER + ALT + SHIFT + T";
        mic = "SUPER + ALT + SHIFT + N";
        system = "SUPER + ALT + Y";
        screenshot = "SUPER + ALT + SHIFT + P";
      };
    };
  };
}
