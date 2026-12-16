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

    # hermes-agent — Nous Research's AI agent CLI (github:NousResearch/hermes-agent).
    hermes-agent.url = "github:NousResearch/hermes-agent";
    hermes-agent.inputs.nixpkgs.follows = "nixpkgs";

    # oh-my-pi (omp) — Can Boluk's coding agent CLI (github:can1357/oh-my-pi).
    oh-my-pi.url = "github:can1357/oh-my-pi";
    oh-my-pi.inputs.nixpkgs.follows = "nixpkgs";

    # skwd-wall — wallpaper selector/engine. Packages live on the `nix` branch.
    skwd-wall.url = "github:liixini/skwd-wall/nix";
    skwd-wall.inputs.nixpkgs.follows = "nixpkgs";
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
      checks.${system}.skwd-theme-opacity =
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        pkgs.runCommand "skwd-theme-opacity-test" {
          nativeBuildInputs = [
            (pkgs.callPackage ./home/skwd-theme/opacity.nix { })
            pkgs.imagemagick
            pkgs.jq
          ];
        } "bash ${./home/skwd-theme/opacity-test.sh} && touch $out";

      # `nix fmt` formats every .nix file in the repo.
      formatter.${system} = nixpkgs.legacyPackages.${system}.nixfmt-rfc-style;

      # `nix flake check` runs these.
      checks.${system}.lock-screen =
        let pkgs = nixpkgs.legacyPackages.${system};
        in pkgs.runCommand "lock-screen-test" { nativeBuildInputs = [ pkgs.jq pkgs.imagemagick ]; } ''
          bash ${./home/niri}/lock-screen-test.sh
          touch $out
        '';
    };
}
