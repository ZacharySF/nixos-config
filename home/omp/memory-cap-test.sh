#!/usr/bin/env bash
# The omp launcher must put each session in omp.slice (where the memory cap is)
# and change nothing else about the call. It needs your systemd user manager,
# so it is not a flake check:
#
#   bash home/omp/memory-cap-test.sh
set -euo pipefail
cd "$(dirname "$0")/../.."

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

# The stand-in omp prints its cgroup and arguments, then exits 7.
launcher=$(nix build --no-link --print-out-paths --impure --expr "$(cat <<'NIX'
  let
    pkgs = (builtins.getFlake (toString ./.)).inputs.nixpkgs.legacyPackages.x86_64-linux;
  in
  pkgs.callPackage ./home/omp/capped.nix {
    omp = pkgs.writeShellScriptBin "omp" ''
      cut -d: -f3 /proc/self/cgroup
      if [ "$1" = nested ]; then exec "$LAUNCHER" inner; fi
      printf '<%s>\n' "$@"
      exit 7
    '';
  }
NIX
)")/bin/omp

export LAUNCHER=$launcher

# Always start outside omp.slice: inside it, as in a check run by an omp
# session, the launcher only has to pass the call on.
from_terminal() {
  systemd-run --user --scope --slice=app.slice --quiet --collect --expand-environment=no -- "$@"
}

rc=0
out=$(from_terminal "$launcher" 'two words' '$HOME ${USER} %u' '') || rc=$?
[ "$rc" = 7 ] || fail "omp exited 7, the launcher exited $rc"
[[ ${out%%$'\n'*} == */omp.slice/*.scope ]] || fail "omp ran in ${out%%$'\n'*}, not in omp.slice"
[ "${out#*$'\n'}" = $'<two words>\n<$HOME ${USER} %u>\n<>' ] || fail "arguments changed: ${out#*$'\n'}"

# An omp started by a session stays in that session.
mapfile -t groups < <(from_terminal "$launcher" nested)
[ "${groups[0]}" = "${groups[1]}" ] || fail "nested omp left its session: ${groups[1]}"

# A script may start omp with an empty environment, as window-name-test.exp does.
out=$(from_terminal env -i PATH="$PATH" "$launcher") || true
[[ ${out%%$'\n'*} == */omp.slice/*.scope ]] || fail "with an empty environment omp ran in '${out%%$'\n'*}', not in omp.slice"

echo "PASS: sessions start in omp.slice with their arguments and exit code intact"
