# Behaviour test for skwd-theme-opacity (run by `nix flake check`).
# Needs skwd-theme-opacity, magick and jq on PATH.
set -euo pipefail

work=$(mktemp -d)
export XDG_CACHE_HOME="$work/cache" XDG_STATE_HOME="$work/state"
cache="$XDG_CACHE_HOME/skwd-wall-v2"
state="$XDG_STATE_HOME/skwd-theme"
mkdir -p "$cache"

fail() { echo "FAIL: $*" >&2; exit 1; }

# Palette skwd-wall writes; only the surface colour matters here.
echo '{"colors":{"surface":{"default":{"color":"#123456"}}}}' > "$cache/scheme.json"

magick -size 320x180 xc:'#0a0a12' "$work/dark.png"
magick -size 320x180 xc:'#5a5a60' "$work/mid.png"
magick -size 320x180 plasma:'#ffffff'-'#c0c0c0' "$work/bright.png"
magick -size 320x180 xc:'#ffffff' "$work/white.png"

apply() { # <wallpaper> [thumb]
  jq -n --arg p "$1" --arg t "${2:-$1}" '{path:$p, thumb:$t, type:"static"}' > "$cache/last-wallpaper.json"
  skwd-theme-opacity
}
opacity() { jq -r .opacity "$state/opacity.json"; }
lt() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a < b) }'; }

apply "$work/dark.png";   dark=$(opacity)
apply "$work/mid.png";    mid=$(opacity)
apply "$work/bright.png"; bright=$(opacity)
apply "$work/white.png";  white=$(opacity)
echo "opacity dark=$dark mid=$mid bright=$bright white=$white"

# Busier/brighter wallpapers get a more opaque background, never fully opaque.
lt "$dark" "$mid" || fail "dark ($dark) should be more transparent than mid ($mid)"
lt "$mid" "$bright" || fail "mid ($mid) should be more transparent than bright ($bright)"
for o in "$dark" "$mid" "$bright" "$white"; do
  lt 0.6999 "$o" && lt "$o" 0.9201 || fail "opacity $o outside [0.70, 0.92]"
done

# Every consumer file carries the same value (white wallpaper is the last apply).
alpha_hex=$(printf '%02x' "$(awk -v o="$white" 'BEGIN { printf "%d", o * 255 + 0.5 }')")
grep -qx "alpha=$white" "$state/foot-alpha.ini" || fail "foot-alpha.ini: $(cat "$state/foot-alpha.ini")"
grep -qx "background=123456$alpha_hex" "$state/fuzzel-alpha.ini" || fail "fuzzel-alpha.ini: $(cat "$state/fuzzel-alpha.ini")"
grep -qx "background-color=#123456$alpha_hex" "$state/mako-alpha.conf" || fail "mako-alpha.conf: $(cat "$state/mako-alpha.conf")"

# Video/scene wallpapers are analysed through their still thumbnail.
apply "$work/clip.mp4" "$work/dark.png"
[ "$(opacity)" = "$dark" ] || fail "thumbnail not used: got $(opacity), want $dark"

# An unreadable wallpaper keeps the last good values instead of clobbering them.
before=$(cat "$state/opacity.json")
apply "$work/missing.png"
[ "$(cat "$state/opacity.json")" = "$before" ] || fail "unreadable wallpaper changed opacity.json"

echo "skwd-theme-opacity: all checks passed"
