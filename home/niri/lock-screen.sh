# lock-screen — hyprlock showing the wallpaper skwd-wall currently has applied.
#
# hyprlock.conf reads its background from a fixed path,
# ~/.cache/lock-screen/wallpaper. Right before locking, point that symlink at
# skwd-wall's current wallpaper. Animated/Wallpaper Engine wallpapers use
# their still thumbnail; anything unreadable falls back to
# $LOCK_SCREEN_FALLBACK so the screen always locks.
# Tested by lock-screen-test.sh.

cache=${XDG_CACHE_HOME:-$HOME/.cache}
state="$cache/skwd-wall-v2/last-wallpaper.json"
link="$cache/lock-screen/wallpaper"

wallpaper=$(jq -r 'if .type == "static" then .path else .thumb end // empty' "$state" 2>/dev/null || true)

case "${wallpaper,,}" in
  *.png | *.jpg | *.jpeg | *.webp) [[ -r $wallpaper ]] || wallpaper=$LOCK_SCREEN_FALLBACK ;;
  *) wallpaper=$LOCK_SCREEN_FALLBACK ;;
esac

mkdir -p "${link%/*}"
ln -sfn "$wallpaper" "$link"
exec hyprlock "$@"
