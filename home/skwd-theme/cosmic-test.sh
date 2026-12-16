# Behaviour test for skwd-cosmic-theme (run by `nix flake check`).
# Needs skwd-cosmic-theme on PATH.
set -euo pipefail

work=$(mktemp -d)
export XDG_CACHE_HOME="$work/cache" XDG_STATE_HOME="$work/state" XDG_CONFIG_HOME="$work/config"
cache="$XDG_CACHE_HOME/skwd-wall-v2"
state="$XDG_STATE_HOME/skwd-theme"
cosmic="$XDG_CONFIG_HOME/cosmic"
mkdir -p "$cache" "$state"

fail() { echo "FAIL: $*" >&2; exit 1; }

dark=com.system76.CosmicTheme.Dark/v2
light=com.system76.CosmicTheme.Light/v2
mode=com.system76.CosmicTheme.Mode/v1
tk=com.system76.CosmicTk/v1
key() { cat "$cosmic/$1/$2"; }
# The "#RRGGBBAA" colour of the first `<field>:` in a theme key file.
colour() { # <dir> <key> <field>
  grep -m1 -o "$3: \"#[0-9A-F]*\"" "$cosmic/$1/$2" | grep -o '#[0-9A-F]*' || true
}
expect() { # <got> <want> <what>
  [ "$1" = "$2" ] || fail "$3: got '$1', want '$2'"
}

scheme() { # <mode> <surface> <primary>
  cat > "$cache/scheme.json" <<EOF
{"mode":"$1","colors":{
  "surface":{"default":{"color":"$2"}},
  "surface_container":{"default":{"color":"#1f1f23"}},
  "surface_container_high":{"default":{"color":"#2a2a2e"}},
  "surface_variant":{"default":{"color":"#47464f"}},
  "on_surface":{"default":{"color":"#e5e1e6"}},
  "primary":{"default":{"color":"$3"}},
  "error":{"default":{"color":"#ffb4ab"}}}}
EOF
}
run() {
  skwd-cosmic-theme --font "JetBrainsMono Nerd Font" --icon-theme Adwaita \
    --radius 12 --control-radius 8 --gap 6 "$@"
}

# Dark wallpaper palette: the built Dark theme carries the palette colours.
scheme dark "#131316" "#ceccff"
echo '{"opacity":0.82}' > "$state/opacity.json"
run
expect "$(colour $dark accent base)" "#CECCFFFF" "accent = primary"
expect "$(colour $dark background base)" "#131316FF" "background = surface"
expect "$(colour $dark primary base)" "#1F1F23FF" "primary container = surface_container"
expect "$(colour $dark secondary base)" "#2A2A2EFF" "secondary container = surface_container_high"
expect "$(colour $dark destructive base)" "#FFB4ABFF" "destructive = error"

# Glass: frosted windows whose transparent background uses the wallpaper opacity
# (0.82 * 255 = 0xD1).
expect "$(key $dark frosted_windows)" true "frosted_windows"
expect "$(key $dark frosted_maximized_apps)" true "frosted_maximized_apps"
expect "$(colour $dark transparent_background base)" "#131316D1" "transparent background"

# Shape follows the Quickshell tokens: 8px controls, 12px surfaces, no pills.
radii=$(tr -d ' \n' < "$cosmic/$dark/corner_radii")
for want in "radius_s:(8.0,8.0,8.0,8.0)" "radius_m:(12.0,12.0,12.0,12.0)" "radius_xl:(12.0,12.0,12.0,12.0)"; do
  [[ $radii == *"$want"* ]] || fail "corner_radii lacks $want: $radii"
done
expect "$(key $dark gaps)" "(0, 6)" "gaps"

# The builder is stored too, so cosmic-settings shows the same theme.
expect "$(key com.system76.CosmicTheme.Dark.Builder/v2 accent)" 'Some("#CECCFFFF")' "builder accent"
expect "$(key $mode is_dark)" true "mode is_dark"

# Toolkit settings: bar font, GTK icon theme, no minimize button (niri has none).
grep -q 'family: "JetBrainsMono Nerd Font"' "$cosmic/$tk/interface_font" || fail "interface_font: $(key $tk interface_font)"
grep -q 'family: "JetBrainsMono Nerd Font"' "$cosmic/$tk/monospace_font" || fail "monospace_font: $(key $tk monospace_font)"
expect "$(key $tk icon_theme)" '"Adwaita"' "icon_theme"
expect "$(key $tk show_minimize)" false "show_minimize"

# A light wallpaper switches the mode and fills the Light theme.
scheme light "#fcf8fd" "#5a598c"
run
expect "$(key $mode is_dark)" false "mode is_dark after light palette"
expect "$(colour $light accent base)" "#5A598CFF" "light accent = primary"

# No palette yet (first login): the fallback scheme is used.
rm "$cache/scheme.json"
fallback="$work/fallback.json"
echo '{"mode":"dark","colors":{"surface":{"default":{"color":"#171b34"}},"primary":{"default":{"color":"#8caff0"}}}}' > "$fallback"
run --fallback-scheme "$fallback"
expect "$(colour $dark accent base)" "#8CAFF0FF" "fallback accent"

# Unreadable palette and no fallback: leave the current theme alone.
before=$(key $dark accent)
run
expect "$(key $dark accent)" "$before" "theme after a missing palette"

# Missing opacity falls back to 0.85 (0xD9).
scheme dark "#131316" "#ceccff"
rm "$state/opacity.json"
run
expect "$(colour $dark transparent_background base)" "#131316D9" "default opacity"

echo "skwd-cosmic-theme: all checks passed"
