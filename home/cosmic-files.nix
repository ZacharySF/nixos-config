# COSMIC Files: the file manager (replaces Nautilus).
#
# Its look comes from skwd-theme (home/skwd-theme): the wallpaper palette,
# glass opacity, font and radii are written into ~/.config/cosmic by
# skwd-cosmic-theme. niri blurs behind the window (home/niri/config.kdl).
{ lib, pkgs, ... }:
let
  desktopFile = "com.system76.CosmicFiles.desktop";
  xdgMime = "${pkgs.xdg-utils}/bin/xdg-mime";
in
{
  home.packages = [ pkgs.cosmic-files ];

  # Folders open in COSMIC Files ("Show in folder", xdg-open ~/dir). Set in the
  # existing ~/.config/mimeapps.list instead of managing the whole file, so
  # associations apps add at runtime (Firefox, VS Code, Tern) keep working.
  home.activation.cosmicFilesDefault = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    if [ "$(${xdgMime} query default inode/directory 2>/dev/null)" != ${desktopFile} ]; then
      run ${xdgMime} default ${desktopFile} inode/directory
    fi
  '';
}
