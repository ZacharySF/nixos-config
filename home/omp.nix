# Oh My Pi / OMP coding agent CLI (github:can1357/oh-my-pi), via its Home
# Manager module.
{ inputs, pkgs, ... }:
{
  imports = [ inputs.oh-my-pi.homeManagerModules.default ];

  programs.omp.enable = true;
  programs.omp.package = pkgs.callPackage ./omp/capped.nix {
    omp = inputs.oh-my-pi.packages.${pkgs.stdenv.hostPlatform.system}.default;
  };

  # Limits for all omp sessions together, tools included; the desktop needs about
  # 4 GB of the 15. Most of what a session holds sits idle, so above MemoryHigh
  # the kernel compresses that into swap. Without swap it takes the terminal and
  # the desktop instead, and typing lags. Runaways still die at MemoryMax. The
  # slider in the bar's System health popover overrides MemoryHigh.
  #
  # A drop-in, not systemd.user.slices: Home Manager restarts a slice whose unit
  # file is new or changed, which closes every session. A drop-in applies live.
  # "10-" keeps it below the slider's 50-MemoryHighScale.conf.
  xdg.configFile."systemd/user/omp.slice.d/10-limits.conf".text = ''
    [Slice]
    MemoryHigh=45%
    MemoryMax=70%
    MemorySwapMax=8G
    CPUWeight=30
  '';

  # Ctrl+P names an omp window; the bar shows the name.
  home.file.".omp/agent/extensions/window-name.ts".source = ./omp/window-name.ts;
  home.file.".omp/agent/keybindings.yml".source = ./omp/keybindings.yml;
}
