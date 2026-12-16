# foot — the Wayland terminal emulator.
#
# home-manager writes ~/.config/foot/foot.ini from the attribute set below.
# Colours come from skwd-wall (home/skwd-theme) via `include`, and the window
# alpha from skwd-theme-opacity (measured from the wallpaper); foot reads both
# when a new window opens.
{ ... }:
{
  programs.foot = {
    enable = true;
    settings = {
      main = {
        font = "Inconsolata:size=12";
        initial-window-size-chars = "150x38";
        pad = "8x8";
        include = [
          "/home/xelo/.local/state/skwd-theme/foot.ini"
          "/home/xelo/.local/state/skwd-theme/foot-alpha.ini"
        ];
      };
    };
  };
}
