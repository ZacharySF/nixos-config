#!/usr/bin/env bash
# Tests for lock-screen.sh: the lock screen must show whatever wallpaper
# skwd-wall currently has applied, with an accent colour taken from it.
# Run: bash home/niri/lock-screen-test.sh (needs jq and imagemagick)
set -euo pipefail

script="$(dirname "$0")/lock-screen.sh"
fails=0

setup() {
  tmp=$(mktemp -d)
  export XDG_CACHE_HOME="$tmp/cache"
  export LOCK_SCREEN_FALLBACK="$tmp/fallback.jpg"
  mkdir -p "$XDG_CACHE_HOME/skwd-wall-v2" "$tmp/bin" "$tmp/walls"
  touch "$LOCK_SCREEN_FALLBACK" "$tmp/walls/a.png" "$tmp/walls/clip-thumb.jpg" "$tmp/walls/clip.mp4"
  # Stub hyprlock: records its arguments, where the wallpaper link points and
  # the accent colour file it would read.
  cat >"$tmp/bin/hyprlock" <<EOF
#!$BASH
printf '%s\n' "\$*" >"$tmp/hyprlock-args"
readlink "$XDG_CACHE_HOME/lock-screen/wallpaper" >"$tmp/hyprlock-saw"
cat "$XDG_CACHE_HOME/lock-screen/colors.conf" >"$tmp/hyprlock-colors" 2>/dev/null || true
EOF
  chmod +x "$tmp/bin/hyprlock"
  PATH="$tmp/bin:$PATH"
}

state() { printf '%s' "$1" >"$XDG_CACHE_HOME/skwd-wall-v2/last-wallpaper.json"; }

# Same shell options writeShellApplication puts in front of the script.
lock() { bash -o errexit -o nounset -o pipefail "$script" "$@"; }

expect_wallpaper() {
  local name=$1 want=$2 got
  got=$(cat "$tmp/hyprlock-saw" 2>/dev/null || echo "<hyprlock not run>")
  if [[ $got == "$want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: lock screen showed '$got', want '$want'"
    fails=$((fails + 1))
  fi
}

expect_accent() {
  local name=$1 want=$2 got
  got=$(cat "$tmp/hyprlock-colors" 2>/dev/null || echo "<no colors.conf>")
  if [[ $got == "\$lockaccent = rgb($want)"$'\n'"\$markupaccent = $want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: colors.conf was '$got', want accent $want"
    fails=$((fails + 1))
  fi
}

wallpaper_of_colour() {
  magick -size 64x36 "xc:$1" "$tmp/walls/solid.png"
  state "{\"type\":\"static\",\"path\":\"$tmp/walls/solid.png\",\"thumb\":\"\"}"
}

setup
state "{\"type\":\"static\",\"path\":\"$tmp/walls/a.png\",\"thumb\":\"$tmp/walls/a.png\"}"
lock --immediate
expect_wallpaper "static wallpaper is shown" "$tmp/walls/a.png"
[[ $(cat "$tmp/hyprlock-args") == "--immediate" ]] || { echo "FAIL arguments not forwarded to hyprlock"; fails=$((fails + 1)); }

setup
state "{\"type\":\"video\",\"path\":\"$tmp/walls/clip.mp4\",\"thumb\":\"$tmp/walls/clip-thumb.jpg\"}"
lock
expect_wallpaper "video wallpaper uses its still thumbnail" "$tmp/walls/clip-thumb.jpg"

setup
state "{\"type\":\"video\",\"path\":\"$tmp/walls/clip.mp4\",\"thumb\":\"$tmp/walls/clip.mp4\"}"
lock
expect_wallpaper "non-image thumbnail falls back" "$LOCK_SCREEN_FALLBACK"

setup
state "{\"type\":\"static\",\"path\":\"$tmp/walls/deleted.png\",\"thumb\":\"\"}"
lock
expect_wallpaper "missing wallpaper file falls back" "$LOCK_SCREEN_FALLBACK"

setup
lock
expect_wallpaper "no skwd-wall state falls back" "$LOCK_SCREEN_FALLBACK"

setup
state "not json"
lock
expect_wallpaper "corrupt skwd-wall state still locks" "$LOCK_SCREEN_FALLBACK"
expect_accent "unreadable image gets the default accent" "e8eef7"

# Accent = the wallpaper's dominant colourful hue at 75% saturation and
# 74% lightness, so it stays readable on the dark lock screen.
setup
wallpaper_of_colour "#ff0000"
lock
expect_accent "red wallpaper gives a light red accent" "ee8b8b"

setup
wallpaper_of_colour "#0000ff"
lock
expect_accent "blue wallpaper gives a light blue accent" "8b8bee"

setup
wallpaper_of_colour "#808080"
lock
expect_accent "grey wallpaper gives the default near-white accent" "e8eef7"

((fails == 0)) && echo "all passed" || { echo "$fails failed"; exit 1; }
