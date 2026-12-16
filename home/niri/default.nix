# Niri: user-level config file + the helper programs its config launches.
#
# The compositor itself is enabled system-wide in
# modules/system/desktop.nix. This module only:
#   1. installs config.kdl to ~/.config/niri/config.kdl
#   2. installs the small tools referenced by that config
#
# config.kdl is kept as a plain KDL file (not translated to Nix) so it stays
# easy to read/diff against the upstream niri default and easy to hand-edit.
{ config, lib, pkgs, ... }:
let
  fallbackWallpaper = ../wallpaper/wallpaper.jpg;

  # Super+Alt+L: hyprlock over skwd-wall's current wallpaper, accent colour
  # taken from it (see lock-screen.sh).
  lock-screen = pkgs.writeShellApplication {
    name = "lock-screen";
    runtimeInputs = with pkgs; [ jq coreutils imagemagick gawk hyprlock ];
    text = ''
      : "''${LOCK_SCREEN_FALLBACK:=${fallbackWallpaper}}"
    '' + builtins.readFile ./lock-screen.sh;
  };
  lockDir = "${config.xdg.cacheHome}/lock-screen";
in
{
  xdg.configFile."niri/config.kdl".source = ./config.kdl;

  # Dark launcher with the same blue border as Niri's active focus ring.
  xdg.configFile."fuzzel/fuzzel.ini".source = ./fuzzel.ini;

  # Without a config, mako's default-timeout is 0 (never expire), so
  # notifications like niri's "Screenshot captured" sit on screen until
  # clicked. Give them a real timeout.
  xdg.configFile."mako/config".source = ./mako.conf;

  # Screen locker. hyprlock speaks ext-session-lock-v1, so it works under Niri
  # with no Hyprland involved. PAM auth for it is enabled system-side in
  # modules/system/desktop.nix.
  xdg.configFile."hypr/hyprlock.conf".source = ./hyprlock.conf;

  # hyprlock.conf sources these; `lock-screen` rewrites them before every
  # lock. Seed them so a bare `hyprlock` (before the first Super+Alt+L) still
  # parses its config and has a background.
  home.activation.seedLockScreen = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p ${lockDir}
    [ -e ${lockDir}/wallpaper ] || run ln -sfn ${fallbackWallpaper} ${lockDir}/wallpaper
    [ -e ${lockDir}/colors.conf ] || run install -m 644 ${pkgs.writeText "lock-screen-colors.conf" ''
      $lockaccent = rgb(e8eef7)
      $markupaccent = e8eef7
    ''} ${lockDir}/colors.conf
  '';

  home.packages = with pkgs; [
    swaybg          # wallpaper (spawned at startup — see config.kdl)
    mako            # notification daemon
    libnotify       # notify-send — used by Claude Code / Codex hooks for desktop popups
    fuzzel          # application launcher (Mod+Tab)
    bzmenu          # bluetooth TUI menu (Mod+B)
    hyprlock        # screen locker
    lock-screen     # Super+Alt+L: hyprlock over the current wallpaper
    brightnessctl   # XF86MonBrightness keys
    playerctl       # XF86Audio media keys
    xwayland-satellite # run X11-only apps under Niri
  ];

  # Keep both existing wallpaper paths available on every installation.
  home.file."pictures/wallpaper.jpg".source = ../wallpaper/wallpaper.jpg;
  xdg.configFile."background".source = ../wallpaper/wallpaper.jpg;
}
