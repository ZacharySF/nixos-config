//! skwd-cosmic-theme: COSMIC apps (COSMIC Files) follow skwd-wall's wallpaper palette.
//!
//! Reads the matugen scheme skwd-wall writes for each wallpaper plus the
//! opacity skwd-theme-opacity measured, feeds them through COSMIC's own
//! `ThemeBuilder`, and writes the built theme, its builder, the light/dark
//! mode and the toolkit settings (font, icons, window buttons) into
//! ~/.config/cosmic. Running COSMIC apps watch those files and re-theme live.
//!
//! An unreadable scheme with no `--fallback-scheme` leaves the theme untouched.

use std::{env, fs, path::PathBuf, process::ExitCode};

use cosmic_config::{Config, ConfigSet, CosmicConfigEntry};
use cosmic_theme::{
    BlurStrength, CornerRadii, Density, Theme, ThemeBuilder, ThemeMode,
    palette::{Srgb, WithAlpha},
};
use serde::Serialize;
use serde_json::Value;

const DEFAULT_OPACITY: f32 = 0.85;

struct Args {
    scheme: PathBuf,
    fallback_scheme: Option<PathBuf>,
    opacity: PathBuf,
    font: String,
    icon_theme: String,
    radius: f32,
    control_radius: f32,
    gap: u32,
}

fn xdg(var: &str, home_rel: &str) -> PathBuf {
    env::var_os(var)
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(env::var_os("HOME").unwrap_or_default()).join(home_rel))
}

fn parse_args() -> Result<Args, String> {
    let mut args = Args {
        scheme: xdg("XDG_CACHE_HOME", ".cache").join("skwd-wall-v2/scheme.json"),
        fallback_scheme: None,
        opacity: xdg("XDG_STATE_HOME", ".local/state").join("skwd-theme/opacity.json"),
        font: String::from("JetBrainsMono Nerd Font"),
        icon_theme: String::from("Cosmic"),
        radius: 12.0,
        control_radius: 8.0,
        gap: 6,
    };
    let mut it = env::args().skip(1);
    while let Some(flag) = it.next() {
        let mut value = || it.next().ok_or(format!("{flag} needs a value"));
        let number = |v: String| v.parse::<f32>().map_err(|e| format!("{flag}: {e}"));
        match flag.as_str() {
            "--scheme" => args.scheme = value()?.into(),
            "--fallback-scheme" => args.fallback_scheme = Some(value()?.into()),
            "--opacity" => args.opacity = value()?.into(),
            "--font" => args.font = value()?,
            "--icon-theme" => args.icon_theme = value()?,
            "--radius" => args.radius = number(value()?)?,
            "--control-radius" => args.control_radius = number(value()?)?,
            "--gap" => args.gap = value()?.parse().map_err(|e| format!("{flag}: {e}"))?,
            _ => return Err(format!("unknown argument {flag}")),
        }
    }
    Ok(args)
}

/// A skwd-wall (matugen) scheme: `{"mode": "dark", "colors": {role: {"default": {"color": "#rrggbb"}}}}`.
struct Scheme {
    dark: bool,
    colors: Value,
}

impl Scheme {
    fn load(path: &PathBuf) -> Option<Self> {
        let json: Value = serde_json::from_str(&fs::read_to_string(path).ok()?).ok()?;
        let colors = json.get("colors")?.clone();
        let dark = json.get("mode").and_then(Value::as_str) != Some("light");
        let scheme = Self { dark, colors };
        // Without these two there is nothing worth building.
        (scheme.role("surface").is_some() && scheme.role("primary").is_some()).then_some(scheme)
    }

    fn role(&self, name: &str) -> Option<Srgb> {
        let hex = self.colors.get(name)?.get("default")?.get("color")?.as_str()?;
        let hex = hex.strip_prefix('#').unwrap_or(hex);
        if hex.len() != 6 {
            return None;
        }
        let v = u32::from_str_radix(hex, 16).ok()?;
        let channel = |shift: u32| ((v >> shift) & 0xff) as f32 / 255.0;
        Some(Srgb::new(channel(16), channel(8), channel(0)))
    }
}

fn read_opacity(path: &PathBuf) -> f32 {
    fs::read_to_string(path)
        .ok()
        .and_then(|s| serde_json::from_str::<Value>(&s).ok())
        .and_then(|v| v.get("opacity")?.as_f64())
        .map(|o| o as f32)
        .filter(|o| (0.3..=1.0).contains(o))
        .unwrap_or(DEFAULT_OPACITY)
}

fn builder(scheme: &Scheme, opacity: f32, args: &Args) -> ThemeBuilder {
    let mut b = if scheme.dark { ThemeBuilder::dark() } else { ThemeBuilder::light() };
    let opaque = |name| scheme.role(name).map(|c| c.with_alpha(1.0));

    b.accent = scheme.role("primary");
    b.window_hint = scheme.role("primary");
    b.bg_color = opaque("surface");
    b.primary_container_bg = opaque("surface_container").or(b.primary_container_bg);
    b.secondary_container_bg = opaque("surface_container_high").or(b.secondary_container_bg);
    b.neutral_tint = scheme.role("surface_variant").or(b.neutral_tint);
    b.text_tint = scheme.role("on_surface").or(b.text_tint);
    b.destructive = scheme.role("error").or(b.destructive);

    // Quickshell's shape: control radius for small widgets, surface radius for
    // everything larger (no pill-shaped buttons or inputs).
    let (s, m) = (args.control_radius, args.radius);
    b.corner_radii = CornerRadii {
        radius_0: [0.0; 4],
        radius_xs: [(s / 2.0).round(); 4],
        radius_s: [s; 4],
        radius_m: [m; 4],
        radius_l: [m; 4],
        radius_xl: [m; 4],
    };
    b.gaps = (0, args.gap);

    // Glass: frosted windows get the wallpaper-driven opacity; niri blurs behind them.
    b.frosted = BlurStrength::Medium;
    b.alpha_map.medium = opacity;
    b.frosted_windows = true;
    b.frosted_maximized_apps = true;
    b
}

#[derive(Serialize)]
enum Weight {
    Normal,
}
#[derive(Serialize)]
enum Stretch {
    Normal,
}
#[derive(Serialize)]
enum Style {
    Normal,
}
/// Same RON shape as libcosmic's `FontConfig`.
#[derive(Serialize)]
#[serde(rename = "FontConfig")]
struct Font<'a> {
    family: &'a str,
    weight: Weight,
    stretch: Stretch,
    style: Style,
}

fn write(args: &Args, scheme: &Scheme) -> Result<(), cosmic_config::Error> {
    let builder = builder(scheme, read_opacity(&args.opacity), args);
    let (builder_config, theme_config) = if scheme.dark {
        (ThemeBuilder::dark_config()?, Theme::dark_config()?)
    } else {
        (ThemeBuilder::light_config()?, Theme::light_config()?)
    };
    builder.write_entry(&builder_config)?;
    builder.build().write_entry(&theme_config)?;

    let mode = ThemeMode { is_dark: scheme.dark, auto_switch: false };
    mode.write_entry(&ThemeMode::config()?)?;

    let font = || Font { family: &args.font, weight: Weight::Normal, stretch: Stretch::Normal, style: Style::Normal };
    let tk = Config::new("com.system76.CosmicTk", 1)?;
    let tx = tk.transaction();
    tx.set("interface_font", font())?;
    tx.set("monospace_font", font())?;
    tx.set("icon_theme", &args.icon_theme)?;
    tx.set("show_minimize", false)?; // niri has no minimize
    tx.set("header_size", Density::Compact)?;
    tx.commit()
}

fn main() -> ExitCode {
    let args = match parse_args() {
        Ok(args) => args,
        Err(e) => {
            eprintln!("skwd-cosmic-theme: {e}");
            return ExitCode::from(2);
        }
    };
    let scheme = Scheme::load(&args.scheme)
        .or_else(|| args.fallback_scheme.as_ref().and_then(Scheme::load));
    let Some(scheme) = scheme else {
        eprintln!("skwd-cosmic-theme: no readable palette at {}; theme left as is", args.scheme.display());
        return ExitCode::SUCCESS;
    };
    match write(&args, &scheme) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("skwd-cosmic-theme: writing COSMIC config failed: {e}");
            ExitCode::FAILURE
        }
    }
}
