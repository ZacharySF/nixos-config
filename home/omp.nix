# Oh My Pi / OMP coding agent CLI (github:can1357/oh-my-pi), via its Home
# Manager module.
{ inputs, pkgs, ... }:
{
  imports = [ inputs.oh-my-pi.homeManagerModules.default ];

  programs.omp.enable = true;
  programs.omp.package = pkgs.callPackage ./omp/capped.nix {
    omp = inputs.oh-my-pi.packages.${pkgs.stdenv.hostPlatform.system}.default;
  };

  # Limits for all omp sessions together, tools included. One runaway test took
  # 11 GB of the 15 and swapped the machine to a standstill; the desktop needs
  # about 4. Without swap the kernel kills the runaway at the cap at once. The
  # slider in the bar's System health popover overrides MemoryMax.
  #
  # A drop-in, not systemd.user.slices: Home Manager restarts a slice whose unit
  # file is new or changed, which closes every session. A drop-in applies live.
  # "10-" keeps it below the slider's 50-MemoryMaxScale.conf.
  xdg.configFile."systemd/user/omp.slice.d/10-limits.conf".text = ''
    [Slice]
    MemoryMax=70%
    MemorySwapMax=0
    CPUWeight=30
  '';

  # Ctrl+P names an omp window; the bar shows the name.
  home.file.".omp/agent/extensions/window-name.ts".source = ./omp/window-name.ts;
  home.file.".omp/agent/keybindings.yml".source = ./omp/keybindings.yml;
}
