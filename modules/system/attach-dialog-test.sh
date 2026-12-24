#!/usr/bin/env bash
# Attaching a file must open COSMIC Files. Asks the built system for a file the
# way an app's attach button does, inside a private niri with the real config.
# Run by `nix flake check` (attach-dialog), which provides the display.
# usage: attach-dialog-test.sh <system> <niri config.kdl>
set -euo pipefail

system=$1
fails=0

work=$(mktemp -d)
export HOME="$work/home" XDG_RUNTIME_DIR="$work/run"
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

expect() { # <name> <got> <want>
  if [[ $2 == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1: got '$2', want '$3'"
    fails=$((fails + 1))
  fi
}

# The session's own startup programs (bar, wallpaper, …) do not belong here.
grep -v '^spawn-' "$2" >"$work/config.kdl"
niri -c "$work/config.kdl" >"$work/niri.log" 2>&1 &
NIRI_SOCKET=$(wait_for find "$XDG_RUNTIME_DIR" -name 'niri.*.sock')
WAYLAND_DISPLAY=$(basename "$NIRI_SOCKET" | cut -d. -f2)
export NIRI_SOCKET WAYLAND_DISPLAY
unset DISPLAY

export XDG_CURRENT_DESKTOP=niri XDG_SESSION_TYPE=wayland
export XDG_CONFIG_DIRS="$system/etc/xdg" XDG_DATA_DIRS="$system/sw/share"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
dbus-daemon --config-file="$system/etc/dbus-1/session.conf" \
  --address="$DBUS_SESSION_BUS_ADDRESS" --nofork >"$work/dbus.log" 2>&1 &
wait_for find "$XDG_RUNTIME_DIR" -name bus >/dev/null

# "Show in folder" starts whatever file manager is registered on the bus, so
# Nautilus must not be startable at all.
nautilus=$(gdbus call --session --dest org.freedesktop.DBus \
  --object-path /org/freedesktop/DBus \
  --method org.freedesktop.DBus.ListActivatableNames | grep -o org.gnome.Nautilus || true)
expect "Nautilus cannot be started" "$nautilus" ""

gdbus call --session --timeout 60 --dest org.freedesktop.portal.Desktop \
  --object-path /org/freedesktop/portal/desktop \
  --method org.freedesktop.portal.FileChooser.OpenFile "" "Attach a file" "{}" >/dev/null
windows() { niri msg --json windows | jq -c ".[] | select($1)"; }
dialog=$(wait_for windows true)
expect "attaching opens COSMIC Files" "$(jq -r .app_id <<<"$dialog")" com.system76.CosmicFilesDialog
expect "the dialog floats over the app" "$(jq -r .is_floating <<<"$dialog")" true

# Qt apps draw their own dialog unless the session tells them to use the portal.
(
  set +u
  # shellcheck source=/dev/null
  . "$system/etc/profiles/per-user/xelo/etc/profile.d/hm-session-vars.sh"
  exec pulseview
) >"$work/pulseview.log" 2>&1 &
first=$(jq .id <<<"$dialog")
app=$(wait_for windows '.title | endswith(" - PulseView")' | jq .id) # not its splash
niri msg action focus-window --id "$app"
open_dialog() {
  wtype -M ctrl o -m ctrl
  sleep 1
  windows ".id != $first and .id != $app"
}
expect "Qt apps open COSMIC Files" "$(wait_for open_dialog | jq -r .app_id)" com.system76.CosmicFilesDialog

exit "$((fails > 0))"
