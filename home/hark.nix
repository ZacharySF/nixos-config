# Push-to-talk dictation into the focused window (github:nunera/hark), with
# Whisper running on this laptop. Mod+BackSpace in niri/config.kdl starts and
# stops it; the GPU driver it needs is in modules/system/hark.nix.
{ inputs, ... }:
{
  imports = [ inputs.hark.homeManagerModules.default ];

  services.hark = {
    enable = true;
    # hark would pick the NPU for the text shown while you speak, and crash:
    # this nixpkgs builds the NPU driver (1.35.0) without its model compiler.
    # nixpkgs with 1.38.0 has it.
    liveDevice = "GPU";
  };
}
