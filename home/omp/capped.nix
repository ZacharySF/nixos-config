# omp started inside omp.slice, one systemd scope per session, so the limits in
# ../omp.nix cover all sessions together with everything they start.
{
  symlinkJoin,
  systemd,
  writeShellScriptBin,
  omp,
}:
let
  launcher = writeShellScriptBin "omp" ''
    read -r cgroup < /proc/self/cgroup
    case $cgroup in
      # Started by an omp session: stay in that session's scope.
      */omp.slice/*) exec ${omp}/bin/omp "$@" ;;
    esac
    # systemd-run finds your user manager through this, also when a script
    # started omp with an empty environment.
    export XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$UID}"
    # The default description is the command line, which would log `omp -p`
    # prompts to the journal. The default unit name comes from the PID, which
    # exec keeps, so it is taken when systemd-run already started this process.
    exec ${systemd}/bin/systemd-run --user --scope --slice=omp.slice --quiet --collect \
      --unit="omp-$$-$EPOCHSECONDS" --description=omp --expand-environment=no -- ${omp}/bin/omp "$@"
  '';
in
# The first path wins, so the launcher takes the place of the package's bin/omp.
symlinkJoin {
  name = "omp-capped";
  paths = [
    launcher
    omp
  ];
}
