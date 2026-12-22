# Oh My Pi / OMP coding agent CLI (github:can1357/oh-my-pi), via its Home
# Manager module.
{ inputs, ... }:
{
  imports = [ inputs.oh-my-pi.homeManagerModules.default ];

  programs.omp.enable = true;

  # Ctrl+P names an omp window; the bar shows the name.
  home.file.".omp/agent/extensions/window-name.ts".source = ./omp/window-name.ts;
  home.file.".omp/agent/keybindings.yml".source = ./omp/keybindings.yml;
}
