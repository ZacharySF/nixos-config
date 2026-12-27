#!/usr/bin/env bash
# Mod+BackSpace must type what is said into the focused window. Presses it before
# and after a recording plays into a virtual microphone, inside a private niri
# with the real config.
# Run by `nix flake check` (hark), which provides the display.
# usage: hark-test.sh <system> <home files> <jfk.wav>
set -euo pipefail

system=$1 files=$2 speech=$3

work=$(mktemp -d)
export HOME="$work/home" XDG_RUNTIME_DIR="$work/run"
export PATH="$PATH:$system/etc/profiles/per-user/xelo/bin" # niri finds hark here
mkdir -p "$HOME"
mkdir -m 700 "$XDG_RUNTIME_DIR"
trap 'kill $(jobs -p) 2>/dev/null || true' EXIT

wait_for() { # <command...>: its output, once it prints something
  local out
  for _ in $(seq 150); do
    out=$("$@" 2>/dev/null) && [ -n "$out" ] && { echo "$out"; return; }
    sleep 0.2
  done
  echo "FAIL timed out waiting for: $*" >&2
  tail -n 20 "$work"/*.log >&2
  exit 1
}

# What plays on this speaker comes out of this microphone. The policy profile
# keeps WirePlumber away from real sound cards.
pipewire >"$work/pipewire.log" 2>&1 &
wait_for find "$XDG_RUNTIME_DIR" -name pipewire-0 >/dev/null
wireplumber --profile policy >"$work/wireplumber.log" 2>&1 &
pw-loopback --capture-props='media.class=Audio/Sink node.name=speaker' \
  --playback-props='media.class=Audio/Source node.name=mic' >"$work/loopback.log" 2>&1 &

# The session's own startup programs (bar, wallpaper, …) do not belong here.
grep -v '^spawn-' "$files/.config/niri/config.kdl" >"$work/config.kdl"
niri -c "$work/config.kdl" >"$work/niri.log" 2>&1 &
NIRI_SOCKET=$(wait_for find "$XDG_RUNTIME_DIR" -name 'niri.*.sock')
WAYLAND_DISPLAY=$(basename "$NIRI_SOCKET" | cut -d. -f2)
export NIRI_SOCKET WAYLAND_DISPLAY

# Start the daemon the way its service does, but the build sandbox has no GPU.
eval "$(sed -n 's/^ExecStart=//p' "$files/.config/systemd/user/hark.service")" \
  --live-device CPU >"$work/hark.log" 2>&1 &
state() { hark status | jq -r --arg state "$1" 'select(.state == $state).state'; }
wait_for state idle >/dev/null

foot tee "$work/typed" >"$work/foot.log" 2>&1 &
focused() { niri msg --json windows | jq '.[] | select(.is_focused).id'; }
wait_for focused >/dev/null

# The virtual display has no window manager to give niri's window the keyboard.
xdotool search --sync --onlyvisible --name '^niri$' windowfocus --sync
xdotool key alt+BackSpace # Mod is Alt while niri runs as a window
wait_for state listening >/dev/null
pw-play --target speaker "$speech"
xdotool key alt+BackSpace
wait_for state idle >/dev/null
xdotool key Return

got=$(wait_for cat "$work/typed" | tr -d '[:punct:]' | tr '[:upper:]' '[:lower:]')
want="and so my fellow americans ask not what your country can do for you ask what you can do for your country"
if [[ $got != "$want" ]]; then
  echo "FAIL Mod+BackSpace types what was said: got '$got', want '$want'"
  exit 1
fi
echo "ok   Mod+BackSpace types what was said"
