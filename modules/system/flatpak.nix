# Flatpak, for apps that only ship there — mainly Sober (Roblox on Linux).
#
# Roblox has no Linux client and its Windows client no longer runs under Wine,
# so Sober (org.vinegarhq.Sober, the Android client wrapped for desktop) is the
# working route. It is distributed only through Flathub.
#
# Apps themselves are installed imperatively, per user:
#   flatpak install --user flathub org.vinegarhq.Sober
# The portals Flatpak needs come from desktop.nix.
{ pkgs, ... }:
{
  services.flatpak.enable = true;

  # Register Flathub system-wide once the network is up; idempotent.
  systemd.services.flatpak-flathub = {
    description = "Add the Flathub Flatpak remote";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    path = [ pkgs.flatpak ];
    serviceConfig.Type = "oneshot";
    script = ''
      flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    '';
  };
}
