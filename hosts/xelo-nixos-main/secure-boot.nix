# Secure Boot: lanzaboote signs the boot loader, kernel and initrd with this
# laptop's own keys in /var/lib/sbctl (created once with `sbctl create-keys`).
# The boot menu is still systemd-boot's.
{ inputs, lib, pkgs, ... }:
{
  imports = [ inputs.lanzaboote.nixosModules.lanzaboote ];

  # lanzaboote installs systemd-boot itself, because it has to sign it.
  boot.loader.systemd-boot.enable = lib.mkForce false;

  boot.lanzaboote = {
    enable = true;
    pkiBundle = "/var/lib/sbctl";

    # When the firmware has no platform key, the boot menu enrolls ours. It adds
    # Microsoft's keys, which Windows needs, and the ones Dell shipped.
    autoEnrollKeys = {
      enable = true;
      includeFirmwareBuiltinKeys = true;
    };
  };

  environment.systemPackages = [ pkgs.sbctl ];
}
