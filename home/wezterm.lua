local wezterm = require "wezterm"
local config = {}

config.enable_tab_bar = false
config.window_close_confirmation = "NeverPrompt"
config.font = wezterm.font "JetBrainsMono Nerd Font"
config.font_size = 11.0
-- Leave room for Fastfetch before Niri applies the final tiled window size.
config.initial_cols = 90
config.initial_rows = 40

-- Colours are rendered by skwd-wall from the wallpaper (home/skwd-theme).
-- Opacity comes from skwd-theme-opacity, measured from the same wallpaper.
-- Watching both files makes open windows restyle when they are rewritten.
local state = wezterm.home_dir .. "/.local/state/skwd-theme/"

local theme = state .. "wezterm.lua"
wezterm.add_to_config_reload_watch_list(theme)
local ok, colors = pcall(dofile, theme)
if ok then
  config.colors = colors
else
  wezterm.log_warn("skwd theme not loaded: " .. tostring(colors))
end

local function wallpaper_opacity()
  local path = state .. "opacity.json"
  wezterm.add_to_config_reload_watch_list(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local raw = f:read("*a")
  f:close()
  local decoded, data = pcall(wezterm.serde.json_decode, raw)
  local o = decoded and type(data) == "table" and tonumber(data.opacity)
  -- Always see-through, never invisible.
  if o and o >= 0.5 and o < 1 then return o end
  return nil
end

local opacity = wallpaper_opacity() or 0.85
config.window_background_opacity = opacity
-- Cells with their own background (prompts, TUI status bars) stay translucent too.
config.text_background_opacity = opacity

return config
