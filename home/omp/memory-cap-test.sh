#!/usr/bin/env bash
# The omp launcher must put each session in omp.slice (where the memory limits
# are) and change nothing else about the call, and the limits must keep idle
# sessions from crowding out the desktop. It needs your systemd user manager, so
# it is not a flake check:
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

# The limits from ../omp.nix on a pretend 200 MB machine, so 1% is 2 MB. A
# session that holds all 200 MB and sits idle must survive and leave half of the
# RAM to the desktop.
limits=$(nix eval --raw --impure --expr '(import ./home/omp.nix { inputs = null; pkgs = null; }).xdg.configFile."systemd/user/omp.slice.d/10-limits.conf".text')
mapfile -t scaled < <(
  sed -nE 's/^(Memory[A-Za-z]+)=([0-9]+)%$/\1 \2/p' <<<"$limits" |
    while read -r limit share; do echo "$limit=$((share * 2))M"; done
  grep -E '^MemorySwapMax=[^%]+$' <<<"$limits"
)

slice=ompcaptest.slice
cleanup() {
  systemctl --user stop "$slice"
  systemctl --user revert "$slice"
}
trap cleanup EXIT
systemctl --user set-property --runtime "$slice" "${scaled[@]}"
systemctl --user start "$slice"
cg=/sys/fs/cgroup$(systemctl --user show -P ControlGroup "$slice")

# tail holds a line in memory until it ends, and this one never does.
systemd-run --user --scope --slice="$slice" --quiet --collect -- \
  bash -c '{ head -c 200M /dev/zero; sleep 60; } | tail >/dev/null' &
for _ in {1..50}; do
  ram=$(($(<"$cg/memory.current") >> 20))
  swapped=$(($(<"$cg/memory.swap.current") >> 20))
  ((ram + swapped < 200)) || break
  sleep 0.2
done
((ram + swapped >= 200)) || fail "an idle 200 MB session under ${scaled[*]} was killed or stalled: $ram MB in RAM, $swapped MB in swap"
((ram <= 100)) || fail "an idle 200 MB session under ${scaled[*]} keeps $ram MB of the 200 MB in RAM"

echo "PASS: sessions start in omp.slice with their arguments and exit code intact, and idle ones leave RAM to the desktop"
