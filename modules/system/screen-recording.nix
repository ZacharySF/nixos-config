# Screen recording with GPU Screen Recorder (hardware-encoded, low overhead).
#
# Screensharing (browser, Discord, Zoom) needs nothing here: it goes through
# the ScreenCast portal that niri's module already provides.
{ pkgs, ... }:
{
  # Intel VA-API driver (iHD) for the Arc iGPU. Without it GPU Screen Recorder
  # can only encode software H.264; with it: hardware H.264, HEVC and AV1.
  # Also gives Firefox/mpv hardware video decode. Merges with the NPU
  # module's own extraPackages entry.
  hardware.graphics.extraPackages = [ pkgs.intel-media-driver ];

  # Installs `gpu-screen-recorder` plus a setcap wrapper for gsr-kms-server,
  # so direct monitor capture (`-w eDP-1`) works without a pkexec prompt.
  programs.gpu-screen-recorder.enable = true;

  # GUI front-end (start/stop, codec, audio sources). Uses the wrapped binary
  # above via /run/wrappers/bin.
  environment.systemPackages = [ pkgs.gpu-screen-recorder-gtk ];
}
