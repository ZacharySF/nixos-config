# skwd-theme-opacity — background opacity that follows the applied wallpaper.
#
# Reads the wallpaper skwd-wall last applied, measures its brightness and
# detail, and maps them to an opacity in [MIN, MAX]: calm dark wallpapers get
# glassier windows, bright or busy ones get denser backgrounds so text stays
# readable. Never fully opaque. Writes one file per consumer into the
# skwd-theme state dir:
#   opacity.json      wezterm, quickshell
#   foot-alpha.ini    foot (include after the colour theme)
#   fuzzel-alpha.ini  fuzzel background = palette surface + alpha
#   mako-alpha.conf   mako background   = palette surface + alpha
# An unreadable wallpaper leaves the previous files untouched.

MIN=0.70
MAX=0.92

cache="${XDG_CACHE_HOME:-$HOME/.cache}/skwd-wall-v2"
state="${XDG_STATE_HOME:-$HOME/.local/state}/skwd-theme"

# Video and scene wallpapers have a still thumbnail; static ones use the image.
wallpaper=$(jq -r '
  if (.thumb // "") != "" then .thumb else (.path // "") end
' "$cache/last-wallpaper.json" 2>/dev/null || true)
[ -n "$wallpaper" ] && [ -r "$wallpaper" ] || exit 0

# Mean luma and its standard deviation (detail), both 0..1, on a small copy.
if ! stats=$(magick "${wallpaper}[0]" -resize '256x256>' -colorspace Gray \
  -format '%[fx:mean] %[fx:standard_deviation]' info: 2>/dev/null); then
  exit 0
fi
read -r luma detail <<<"$stats"

opacity=$(awk -v l="$luma" -v d="$detail" -v lo="$MIN" -v hi="$MAX" 'BEGIN {
  o = 0.66 + 0.30 * l + 0.40 * d
  if (o < lo) o = lo
  if (o > hi) o = hi
  printf "%.2f", o
}')
alpha=$(awk -v o="$opacity" 'BEGIN { printf "%02x", int(o * 255 + 0.5) }')

surface=$(jq -r '.colors.surface.default.color // empty' "$cache/scheme.json" 2>/dev/null || true)
surface=${surface#\#}
[[ $surface =~ ^[0-9a-fA-F]{6}$ ]] || surface=1a1b26

mkdir -p "$state"
put() { # <file> <content>: atomic, so watchers never read a partial file
  local tmp
  tmp=$(mktemp "$state/.$1.XXXXXX")
  printf '%s\n' "$2" >"$tmp"
  chmod 644 "$tmp"
  mv -f "$tmp" "$state/$1"
}

put opacity.json "$(jq -cn --argjson o "$opacity" --argjson l "$luma" --argjson d "$detail" \
  --arg w "$wallpaper" '{opacity: $o, luma: $l, detail: $d, wallpaper: $w}')"
put foot-alpha.ini "[colors-dark]
alpha=$opacity
[colors-light]
alpha=$opacity"
put fuzzel-alpha.ini "[colors]
background=$surface$alpha"
put mako-alpha.conf "background-color=#$surface$alpha"

makoctl reload >/dev/null 2>&1 || true
