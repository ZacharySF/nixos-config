# Desktop: Niri (Wayland compositor) + the session plumbing around it.
#
# There is no full desktop environment (no GNOME/KDE). Niri is a
# scrollable-tiling compositor; the bar, launcher, notifications, lock screen
# etc. are separate programs configured per-user in ../../home/.
{ config, lib, pkgs, ... }:
{
  # Installs Niri and registers a `niri` / `niri-session` and a desktop entry.
  programs.niri.enable = true;

  # greetd: minimal login manager. The greeter is a Quickshell login screen
  # (./greeter) in a private niri: it asks for xelo's password and launches a
  # Niri session on success. If it fails to start it falls back to tuigreet.
  services.greetd = {
    enable = true;
    settings.default_session = {
      command = pkgs.lib.getExe (pkgs.callPackage ./greeter { });
    };
  };

  # Tell Chromium/Electron apps to use native Wayland.
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  # xdg portals: screen sharing, "open file" dialogs, etc. for sandboxed and
  # toolkit apps. gtk backend covers most; niri ships its own portal via the
  # niri module for screencast.
  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk pkgs.xdg-desktop-portal-cosmic ];
  };
  # Pin the portal backend explicitly. Without this, xdg-desktop-portal-gnome
  # (pulled in transitively, not asked for anywhere in this config — there is
  # no GNOME session here) gets dbus-activated alongside the gtk portal we
  # actually want, running two portal implementations for no reason.
  xdg.portal.config.common.default = [ "gtk" ];

  # Attach, open and save dialogs are COSMIC Files (home/cosmic-files.nix).
  # niri's module sets its session's portals itself, past the gtk default above:
  # dialogs go to Nautilus, and Nautilus also answers "Show in folder".
  programs.niri.useNautilus = false;
  xdg.portal.config.niri."org.freedesktop.impl.portal.FileChooser" = lib.mkForce "cosmic";
  # The portal reads its routing once, at start. Restart it when a rebuild
  # changes that, or attach buttons follow the old one until the next login.
  systemd.user.services.xdg-desktop-portal = {
    restartTriggers = [ config.environment.etc."xdg/xdg-desktop-portal/niri-portals.conf".source ];
    enableDefaultPath = false; # it starts apps, which need the session's PATH
  };

  # speech-dispatcher gets dbus-activated by something in the GTK/a11y stack
  # even though nothing here uses a screen reader. Mask it; if you ever wire
  # up accessibility/TTS, flip this back.
  systemd.user.services.speech-dispatcher.enable = false;
  systemd.user.sockets.speech-dispatcher.enable = false;

  # When the kernel OOM killer kills ONE process inside a user unit, systemd's
  # default (OOMPolicy=stop) then stops the WHOLE unit. Apps launched by niri
  # each get a scope (app-niri-wezterm-<pid>.scope), so a runaway child — e.g.
  # a dev server spawned by an agent — took the terminal window and every
  # process in it (omp, shells) down with it. `continue` lets the kernel kill
  # only the offending process and leaves the rest of the scope running.
  systemd.user.settings.Manager.DefaultOOMPolicy = "continue";

  # Short on memory, the kernel keeps evicting and rereading the code of running
  # programs before it kills anything, and the desktop freezes. Keep what was
  # used in the last second in RAM and kill the largest process instead. This
  # also covers what omp starts outside its own cap (home/omp.nix): Docker
  # containers and Nix builds.
  boot.kernel.sysfs.kernel.mm.lru_gen.min_ttl_ms = 1000;

  # RAM the desktop keeps while omp could give some up. The kernel only honours it
  # if every group above has it as well; home/omp.nix gives it to the programs and
  # niri, and takes it back in omp's sleep mode.
  systemd.slices.user = {
    overrideStrategy = "asDropin";
    sliceConfig.MemoryLow = "6G";
  };
  systemd.slices."user-" = {
    overrideStrategy = "asDropin";
    sliceConfig.MemoryLow = "6G";
  };
  systemd.services."user@" = {
    overrideStrategy = "asDropin";
    serviceConfig.MemoryLow = "6G";
  };

  # Firefox system-wide (so it works regardless of the user environment state).
  programs.firefox.enable = true;
  programs.chromium.enable = true;

  # GTK / GNOME app support without the full desktop:
  programs.dconf.enable = true;                 # GTK apps store settings here
  services.gnome.gnome-keyring.enable = true;   # Secret Service API (logins, tokens)
  security.pam.services.greetd.enableGnomeKeyring = true; # unlock keyring at login

  # hyprlock (home/niri) authenticates through its own PAM service; without
  # this entry it falls back to `su` and the screen can never be unlocked.
  security.pam.services.hyprlock = { };

  services.dbus.implementation = "dbus"; # keep classic dbus; broker requires reboot to switch
  services.printing.enable = true; # CUPS
  services.printing.drivers = [ pkgs.brlaser ]; # open-source driver for Brother lasers

  # Brother MFC-L2750DW on USB. Declared here so the queue exists after every
  # rebuild instead of being clicked together in the CUPS web UI. The URI leaves
  # out `?serial=` because this repo is public; CUPS then matches by model.
  hardware.printers = {
    ensurePrinters = [
      {
        name = "Brother_MFC-L2750DW";
        description = "Brother MFC-L2750DW (USB)";
        deviceUri = "usb://Brother/MFC-L2750DW%20series";
        model = "drv:///brlaser.drv/brl2750d.ppd";
        ppdOptions.PageSize = "Letter";
      }
    ];
    ensureDefaultPrinter = "Brother_MFC-L2750DW";
  };

  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono # UI + terminal font with icons (used by ironbar/niri)
    nerd-fonts.symbols-only   # icon glyphs to patch into other fonts
    inconsolata               # foot terminal font
    (google-fonts.override { fonts = [ "Syne" "Outfit" ]; }) # lock + login screen: clock (Syne), card text (Outfit)
    source-serif              # rika! resume templates (HTML): headings
    source-sans               # rika! resume templates (HTML): body
  ];
}
