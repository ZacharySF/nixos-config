# Impactor — signs iPhone and iPad apps (.ipa) with an Apple account and installs
# them over USB (github:claration/impactor). `plumeimpactor` is the app, `plumesign`
# the same thing for the terminal.
#
# Upstream was archived in December 2026, so 2.7.3 is the last release. nixpkgs has
# it too, but since then nobody can sign in with it. Impactor signs in as a Mac that
# a server lends it, and sign-in.patch deals with two things Apple now refuses:
#   - HTTP 503: a Mac whose system is spelled "macOS" instead of "Mac OS X".
#   - Error -29004: about half of all new Macs, at random. It registers another one.
#
# If sign-in breaks again, see what the tools that are still maintained changed:
#   https://github.com/nab138/isideload/commits/main (the library behind iloader)
#   https://github.com/paulstraw/slashplayed/pull/198 (where this fix comes from)
{
  lib,
  autoPatchelfHook,
  fetchFromGitHub,
  gtk3,
  libayatana-appindicator,
  libGL,
  pkg-config,
  rustPlatform,
  vulkan-loader,
}:
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "impactor";
  version = "2.7.3";

  src = fetchFromGitHub {
    owner = "claration";
    repo = "impactor";
    tag = "v${finalAttrs.version}";
    hash = "sha256-AoD7Vv/aH5E5WKea9CGckTPAbZtcBq5tDpmSNuDmEGo=";
  };
  cargoHash = "sha256-PrH0zoeUvRx/mKguce69xuMvoH/UFOA107exBkgqeew=";

  patches = [ ./sign-in.patch ];

  # "Start at login" would record this version's store path, and garbage collection
  # deletes that after an update. ../../modules/system/impactor.nix installs it here.
  postPatch = ''
    substituteInPlace apps/plumeimpactor/src/startup.rs --replace-fail \
      'std::env::current_exe()' 'Ok("/run/current-system/sw/bin/plumeimpactor".into())'
  '';

  nativeBuildInputs = [
    autoPatchelfHook
    pkg-config
  ];
  buildInputs = [ gtk3 ];
  # Opened by name at run time: the tray icon and the GPU drivers.
  runtimeDependencies = [
    libayatana-appindicator
    libGL
    vulkan-loader
  ];

  cargoBuildFlags = [
    "--package=plumeimpactor"
    "--package=plumesign"
  ];
  # Upstream spends build time and memory on a small download.
  env = {
    CARGO_PROFILE_RELEASE_CODEGEN_UNITS = "16";
    CARGO_PROFILE_RELEASE_DEBUG = "0";
    CARGO_PROFILE_RELEASE_LTO = "off";
  };

  # Upstream's tests need the network; `nix flake check` runs sign-in-test.py.
  doCheck = false;

  # The launcher entry still has the app's old name, Plume Impactor.
  postInstall = ''
    install -Dm644 package/linux/dev.khcrysalis.PlumeImpactor.desktop -t $out/share/applications
    substituteInPlace $out/share/applications/dev.khcrysalis.PlumeImpactor.desktop \
      --replace-fail 'Name=Plume Impactor' 'Name=Impactor'
    cp -r package/linux/icons $out/share/icons
  '';

  meta = {
    description = "Signs and installs iOS apps with an Apple account";
    homepage = "https://github.com/claration/impactor";
    license = with lib.licenses; [
      mit
      mpl20
    ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "plumeimpactor";
  };
})
