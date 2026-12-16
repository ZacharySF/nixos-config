# skwd-cosmic-theme: writes COSMIC's theme config from skwd-wall's palette
# (see src/main.rs). Used by home/skwd-theme for COSMIC Files.
{ lib, rustPlatform }:
rustPlatform.buildRustPackage {
  pname = "skwd-cosmic-theme";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [ ./Cargo.toml ./Cargo.lock ./src ];
  };

  cargoLock = {
    lockFile = ./Cargo.lock;
    allowBuiltinFetchGit = true; # libcosmic (and its iced submodule) from git
  };

  meta = {
    description = "Write COSMIC's theme config from skwd-wall's wallpaper palette";
    mainProgram = "skwd-cosmic-theme";
    platforms = lib.platforms.linux;
  };
}
