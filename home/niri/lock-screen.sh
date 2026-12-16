# lock-screen — hyprlock showing the wallpaper skwd-wall currently has applied.
#
# hyprlock.conf reads two things from ~/.cache/lock-screen/, refreshed here
# right before locking:
#   wallpaper    symlink to skwd-wall's current wallpaper. Animated/Wallpaper
#                Engine wallpapers use their still thumbnail; anything
#                unreadable falls back to $LOCK_SCREEN_FALLBACK so the screen
#                always locks.
#   colors.conf  the wallpaper's dominant colourful hue at 75% saturation /
#                74% lightness (readable on the dimmed lock screen), as
#                `$lockaccent` (hyprlock colour) and `$markupaccent` (bare hex
#                for Pango markup). Grey/black-and-white wallpapers get
#                near-white.
# Tested by lock-screen-test.sh.

cache=${XDG_CACHE_HOME:-$HOME/.cache}
state="$cache/skwd-wall-v2/last-wallpaper.json"
dir="$cache/lock-screen"

wallpaper=$(jq -r 'if .type == "static" then .path else .thumb end // empty' "$state" 2>/dev/null || true)

case "${wallpaper,,}" in
  *.png | *.jpg | *.jpeg | *.webp) [[ -r $wallpaper ]] || wallpaper=$LOCK_SCREEN_FALLBACK ;;
  *) wallpaper=$LOCK_SCREEN_FALLBACK ;;
esac

# 64x36 RGB thumbnail as one byte value per line; empty if the image is unreadable.
pixels() { magick "$1" -resize '64x36!' -depth 8 rgb:- 2>/dev/null | od -An -v -tu1 || true; }

accent=$(pixels "$wallpaper" | awk '
  function abs(x) { return x < 0 ? -x : x }
  { for (i = 1; i <= NF; i++) v[n++] = $i / 255 }
  END {
    for (i = 0; i + 2 < n; i += 3) {
      r = v[i]; g = v[i + 1]; b = v[i + 2]
      mx = r > g ? (r > b ? r : b) : (g > b ? g : b)
      mn = r < g ? (r < b ? r : b) : (g < b ? g : b)
      l = (mx + mn) / 2
      s = mx == mn ? 0 : (mx - mn) / (1 - abs(2 * l - 1))
      wt = s * s * (1 - abs(l - 0.55))      # favour colourful, mid-light pixels
      R += r * wt; G += g * wt; B += b * wt; W += wt
    }
    if (W < 4) { print "e8eef7"; exit }    # no real colour in the image
    r = R / W; g = G / W; b = B / W
    mx = r > g ? (r > b ? r : b) : (g > b ? g : b)
    mn = r < g ? (r < b ? r : b) : (g < b ? g : b)
    d = mx - mn; h = 0
    if (d > 0) {
      if (mx == r) h = (g - b) / d
      else if (mx == g) h = (b - r) / d + 2
      else h = (r - g) / d + 4
    }
    h = (h * 60 + 360) % 360
    # HSL(h, 75%, 74%) -> RGB
    c = (1 - abs(2 * 0.74 - 1)) * 0.75
    x = c * (1 - abs((h / 60) % 2 - 1))
    m = 0.74 - c / 2
    if (h < 60) { r = c; g = x; b = 0 } else if (h < 120) { r = x; g = c; b = 0 }
    else if (h < 180) { r = 0; g = c; b = x } else if (h < 240) { r = 0; g = x; b = c }
    else if (h < 300) { r = x; g = 0; b = c } else { r = c; g = 0; b = x }
    printf "%02x%02x%02x\n", int((r + m) * 255 + 0.5), int((g + m) * 255 + 0.5), int((b + m) * 255 + 0.5)
  }')

mkdir -p "$dir"
ln -sfn "$wallpaper" "$dir/wallpaper"
# shellcheck disable=SC2016 # the $names are hyprlock variables, written literally
printf '$lockaccent = rgb(%s)\n$markupaccent = %s\n' "$accent" "$accent" >"$dir/colors.conf"
exec hyprlock "$@"
