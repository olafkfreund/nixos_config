# nixarchy-meetingai: meeting copilot. A user daemon records and transcribes
# calls with Parakeet in-process (or Deepgram), answers questions with the AI
# subscriptions (Claude, Antigravity, OpenCode, Codex) or Ollama, and writes
# notes; the Omarchy shell plugin nixarchy.meetingai is its overlay and bar
# widget. Ollama Cloud and Deepgram read the agenix secrets api-ollama and
# api-deepgram. The echo-cancelled mic needs one PipeWire restart (or login).
#
# One-time steps per machine (both files are user-owned):
#   omarchy plugin enable nixarchy.meetingai --section right
#   add `pcall(require, "hypr.meetingai-binds")` to ~/.config/hypr/bindings.lua
{ inputs, pkgs, ... }:
{
  # Find a past meeting from the Omarchy menu (nixarchy-meetingai #139).
  programs.nixarchy.menu.extraEntries.meetings = {
    icon = "󰍩";
    label = "Meetings";
    description = "Find a past meeting";
    action = "nixarchy-meetingai-menu";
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
      # Keep the overlay out of screen shares (nixarchy-meetingai #144). Only the compact
      # card is hidden; the full view blacks out its whole monitor in a share.
      layerRules.noScreenShare = true;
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
