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
    # The default description is the command line, which would log `omp -p`
    # prompts to the journal.
    exec ${systemd}/bin/systemd-run --user --scope --slice=omp.slice --quiet --collect \
      --description=omp --expand-environment=no -- ${omp}/bin/omp "$@"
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
