{
  description = "xelo's NixOS configuration — external and internal drive hosts (Intel laptop, Niri/Wayland)";

  inputs = {
    # nixpkgs — the package set. `nixos-unstable` is a rolling branch that is
    # still gated by CI, so it is reasonably safe day to day.
    #
    # The committed flake.lock pins reproducible package revisions. Move it forward
    # with `nix flake update` whenever you want newer packages.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # home-manager — manages everything inside $HOME (dotfiles, user packages).
    # `.follows` makes it use the SAME nixpkgs as the system, so there is only
    # ever one version of every library in the closure.
    home-manager.url = "github:nix-community/home-manager/master";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    # spicetify-nix — declarative Spotify (spicetify) theming.
    spicetify-nix.url = "github:Gerg-L/spicetify-nix";
    spicetify-nix.inputs.nixpkgs.follows = "nixpkgs";

    # oh-my-pi (omp) — Can Boluk's coding agent CLI (github:can1357/oh-my-pi).
    oh-my-pi.url = "github:can1357/oh-my-pi";
    oh-my-pi.inputs.nixpkgs.follows = "nixpkgs";

    # skwd-wall — wallpaper selector/engine. Packages live on the `nix` branch.
    skwd-wall.url = "github:liixini/skwd-wall/nix";
    skwd-wall.inputs.nixpkgs.follows = "nixpkgs";

    # hark — push-to-talk dictation, transcribed on this laptop.
    # It keeps its own nixpkgs: hark is only tested with the OpenVINO from there.
    hark.url = "github:nunera/hark";
  };

  outputs =
    { self, nixpkgs, home-manager, spicetify-nix, ... }@inputs:
    let
      system = "x86_64-linux";
      mkHost = host: nixpkgs.lib.nixosSystem {
        inherit system;

        # Makes `inputs` available to every module via its argument set.
        specialArgs = { inherit inputs; };

        modules = [
          # ---- The machine ----
          host

          # ---- home-manager wired in as a NixOS module ----
          # This means ONE command (`nixos-rebuild switch`) builds both the
          # system and the user environment. No separate `home-manager switch`.
          home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;      # share the system nixpkgs
            home-manager.useUserPackages = true;    # install into /etc/profiles
            home-manager.backupFileExtension = "hm-backup"; # rename clashing files instead of failing
            home-manager.extraSpecialArgs = { inherit inputs; };
            home-manager.users.xelo = import ./home;
            home-manager.sharedModules = [ spicetify-nix.homeManagerModules.default ];
          }
        ];
      };

    in
    {
      nixosConfigurations = {
        xelo-nixos = mkHost ./hosts/xelo-nixos;
        xelo-nixos-main = mkHost ./hosts/xelo-nixos-main;
      };

      # `nix flake check` runs these.
      checks.${system} =
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          skwd-theme-opacity = pkgs.runCommand "skwd-theme-opacity-test" {
            nativeBuildInputs = [
              (pkgs.callPackage ./home/skwd-theme/opacity.nix { })
              pkgs.imagemagick
              pkgs.jq
            ];
          } "bash ${./home/skwd-theme/opacity-test.sh} && touch $out";

          lock-screen = pkgs.runCommand "lock-screen-test" {
            nativeBuildInputs = [ pkgs.jq pkgs.imagemagick ];
          } "bash ${./home/niri}/lock-screen-test.sh && touch $out";

          skwd-cosmic-theme = pkgs.runCommand "skwd-cosmic-theme-test" {
            nativeBuildInputs = [ (pkgs.callPackage ./pkgs/skwd-cosmic-theme { }) ];
          } "bash ${./home/skwd-theme/cosmic-test.sh} && touch $out";

          # niri's NixOS module sends attach dialogs to Nautilus by default, so
          # a nixpkgs update has to pass this.
          attach-dialog = pkgs.runCommand "attach-dialog-test" {
            nativeBuildInputs = with pkgs; [
              dbus glib jq niri pulseview wtype xvfb-run mesa.llvmpipeHook
            ];
            # niri loads these at runtime to run as an X11 window.
            LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath (with pkgs; [
              libx11 libxcursor libxi libxkbcommon
            ]);
          } ''
            xvfb-run -s "-screen 0 1600x1000x24" bash ${./modules/system/attach-dialog-test.sh} \
              ${self.nixosConfigurations.xelo-nixos-main.config.system.build.toplevel} \
              ${./home/niri/config.kdl} && touch $out
          '';

          # hark depends on niri's binds, focus and virtual keyboard, so a niri
          # or hark update has to pass this.
          hark =
            let
              host = self.nixosConfigurations.xelo-nixos-main.config;
            in
            pkgs.runCommand "hark-test" {
              nativeBuildInputs = with pkgs; [
                foot jq niri pipewire wireplumber xdotool xvfb-run mesa.llvmpipeHook
              ];
              # niri loads these at runtime to run as an X11 window.
              LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath (with pkgs; [
                libx11 libxcursor libxi libxkbcommon
              ]);
              speech = pkgs.fetchurl {
                url = "https://raw.githubusercontent.com/ggml-org/whisper.cpp/v1.9.2/samples/jfk.wav";
                hash = "sha256-Wd+5pKyzb+Kir/wUusvuKSD/Q1yxPMMUoIwT9munhg4=";
              };
            } ''
              xvfb-run -s "-screen 0 1600x1000x24" bash ${./home/hark-test.sh} \
                ${host.system.build.toplevel} \
                ${host.home-manager.users.xelo.home-files} "$speech" && touch $out
            '';

          # The window-name extension leans on omp's composer keys and title
          # prefix, so an omp update has to pass this.
          omp-window-name = pkgs.runCommand "omp-window-name-test" {
            nativeBuildInputs = [ pkgs.expect inputs.oh-my-pi.packages.${system}.default ];
            LANG = "C.UTF-8";
          } "expect ${./home/omp}/window-name-test.exp && touch $out";

          # The job queue hooks into omp's tool calls, so an omp update has to pass
          # this too.
          omp-job-queue = pkgs.runCommand "omp-job-queue-test" {
            nativeBuildInputs = [ pkgs.python3 inputs.oh-my-pi.packages.${system}.default ];
          } "python3 ${./home/omp}/job-queue-test.py && touch $out";

          # Impactor signs in as a Mac, and Apple refuses many of them.
          impactor-sign-in = pkgs.runCommand "impactor-sign-in-test" {
            nativeBuildInputs = [ (pkgs.python3.withPackages (python: [ python.trustme ])) ];
          } "python ${./pkgs/impactor/sign-in-test.py} ${pkgs.callPackage ./pkgs/impactor { }}/bin/plumesign && touch $out";

          # The theme writer must build themes with the same libcosmic as COSMIC
          # Files, or a schema change can leave keys the app no longer reads.
          skwd-cosmic-theme-libcosmic = pkgs.runCommand "skwd-cosmic-theme-libcosmic" { } ''
            rev() { grep -m1 -o 'pop-os/libcosmic[^"]*#[0-9a-f]*' "$1" | sed 's/.*#//'; }
            app=$(rev ${pkgs.cosmic-files.cargoDeps}/Cargo.lock)
            ours=$(rev ${./pkgs/skwd-cosmic-theme/Cargo.lock})
            [ -n "$app" ] && [ "$app" = "$ours" ] || {
              echo "libcosmic: cosmic-files uses '$app', skwd-cosmic-theme uses '$ours'." >&2
              echo "Set rev = \"$app\" in pkgs/skwd-cosmic-theme/Cargo.toml and run cargo update." >&2
              exit 1
            }
            touch $out
          '';
        };

      # `nix fmt` formats every .nix file in the repo.
      formatter.${system} = nixpkgs.legacyPackages.${system}.nixfmt-rfc-style;
    };
}
