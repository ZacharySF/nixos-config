# Impactor — signs iPhone and iPad apps (.ipa) and installs them over USB
# (package: ../../pkgs/impactor).
{ pkgs, ... }:
{
  environment.systemPackages = [ (pkgs.callPackage ../../pkgs/impactor { }) ];

  # Carries every USB connection to an iPhone or iPad. Without it Impactor shows no
  # device, and no error either.
  services.usbmuxd.enable = true;
}
