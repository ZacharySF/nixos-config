# Oh My Pi / OMP coding agent CLI (github:can1357/oh-my-pi), via its Home
# Manager module.
{ inputs, pkgs, ... }:
let
  omp-mode = pkgs.writeShellScriptBin "omp-mode" ''
    exec ${pkgs.python3}/bin/python3 ${./omp/mode.py} "$@"
  '';

  # What sleep mode changes about the limits below.
  sleepLimits = pkgs.linkFarmFromDrvs "omp-sleep-limits" [
    (pkgs.writeText "omp.slice.conf" ''
      [Slice]
      CPUWeight=100
      MemoryHigh=80%
      MemoryMax=90%
      MemorySwapMax=12G
    '')
    (pkgs.writeText "omp-jobs.slice.conf" ''
      [Slice]
      CPUWeight=100
      MemoryHigh=65%
      MemoryMax=80%
    '')
    (pkgs.writeText "app.slice.conf" ''
      [Slice]
      MemoryLow=0
    '')
    (pkgs.writeText "session.slice.conf" ''
      [Slice]
      MemoryLow=0
    '')
  ];
in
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
  # CPUWeight=idle runs them only while nothing else wants the core. A low number
  # is not enough: it shares time fairly over a while, but with 12 busy tests an
  # audio program still missed 14% of its 10 ms deadlines, and none like this.
  #
  # A drop-in, not systemd.user.slices: Home Manager restarts a slice whose unit
  # file is new or changed, which closes every session. A drop-in applies live.
  # "10-" keeps it below the slider's 50-MemoryHighScale.conf.
  xdg.configFile."systemd/user/omp.slice.d/10-limits.conf".text = ''
    [Slice]
    MemoryHigh=45%
    MemoryMax=70%
    MemorySwapMax=8G
    CPUWeight=idle
  '';

  # Of that, what sessions started: tests, builds, browsers. omp-mode moves them
  # here, away from the session, so a test that runs out of RAM stalls itself and
  # not the chat you are typing in.
  xdg.configFile."systemd/user/omp-jobs.slice.d/10-limits.conf".text = ''
    [Slice]
    MemoryHigh=30%
    MemoryMax=50%
    CPUWeight=idle
  '';

  # RAM the desktop keeps while omp could give some up. Only counts together with
  # the same for the whole login session, in modules/system/desktop.nix.
  xdg.configFile."systemd/user/app.slice.d/10-memory.conf".text = ''
    [Slice]
    MemoryLow=5G
  '';
  xdg.configFile."systemd/user/session.slice.d/10-memory.conf".text = ''
    [Slice]
    MemoryLow=1G
  '';

  # Work and sleep mode, and the queue for tests and builds of all sessions.
  home.packages = [ omp-mode ];
  systemd.user.services.omp-mode = {
    Unit.Description = "omp work and sleep modes";
    Service = {
      ExecStart = "${omp-mode}/bin/omp-mode serve --sleep-limits ${sleepLimits}";
      Environment = [ "PATH=${pkgs.systemd}/bin" ];
      Restart = "always";
      RestartSec = 1;
    };
    Install.WantedBy = [ "default.target" ];
  };
  # Made at login: the bar only notices changes in a directory that was there when it
  # started, and it may start before the service.
  systemd.user.tmpfiles.rules = [ "d %t/omp-mode 0700" ];
  home.file.".omp/agent/extensions/job-queue.ts".source = ./omp/job-queue.ts;

  # Ctrl+P names an omp window; the bar shows the name.
  home.file.".omp/agent/extensions/window-name.ts".source = ./omp/window-name.ts;
  home.file.".omp/agent/keybindings.yml".source = ./omp/keybindings.yml;
}
