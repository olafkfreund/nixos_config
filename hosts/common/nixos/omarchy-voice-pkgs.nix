# omarchy-voice's home-manager module defaults its package to the flake's own
# nixpkgs instance, which never sees overlays/upstream-fixes.nix. Its python
# closure (piper-tts -> pyopenjtalk-plus) then carries upstream breakage the
# overlay already fixes. Build it against our pkgs for those three arguments only;
# everything else is the same nixpkgs revision and stays cached. whisper-cpp-vulkan: its llama-cpp (#3992).
{ lib, pkgs, ... }:
{
  home-manager.sharedModules = [
    # Only users that have omarchy-voice; the agent user (#3677) does not.
    ({ options, ... }: {
      config = lib.optionalAttrs (options.programs ? omarchy-voice) {
        programs.omarchy-voice.package = options.programs.omarchy-voice.package.default.override {
          inherit (pkgs) python3Packages piper-tts whisper-cpp-vulkan;
        };
      };
    })
  ];
}
