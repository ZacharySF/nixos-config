# The Arc GPU's compute driver. hark (home/hark.nix) does not start without it.
{ pkgs, ... }:
{
  hardware.graphics.extraPackages = [ pkgs.intel-compute-runtime ];
}
