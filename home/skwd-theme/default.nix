# skwd-theme — app colours follow the palette skwd-wall derives from each wallpaper.
#
# Uses skwd-wall's own "integrations" (config.json). For every app:
#   templates/<app>-theme.*  colour-only template, copied into
#                            ~/.config/skwd-wall-v2/matugen/templates/ if missing
#                            (so edits made there survive rebuilds)
#   output                   rendered by skwd into ~/.local/state/skwd-theme/
#                            (btop: its themes dir); the app's Nix-managed config
#                            includes it. A fallback copy is seeded if missing.
#   hook                     reload command, installed at a stable path under
#                            ~/.config/skwd-theme/hooks/ so config.json never has
#                            to change when store paths do.
# Integrations are added by name, preserving existing entries and GUI settings,
# except the managed Quickshell entry and the retired Ironbar integration.
#
# Transparency follows the wallpaper too: skwd-theme-opacity (opacity.sh)
# measures the applied wallpaper and writes opacity.json plus foot/fuzzel/mako
# alpha includes into the same state dir. A systemd path unit re-runs it
# whenever skwd-wall rewrites its palette or last-applied wallpaper.
#
# COSMIC apps (COSMIC Files) read a full built theme, not a template, so
# skwd-cosmic-theme (pkgs/skwd-cosmic-theme) runs the palette and opacity
# through COSMIC's own ThemeBuilder into ~/.config/cosmic whenever either
# changes; the apps re-theme live. Font, radii and gaps come from the shared
# desktop-style tokens (home/quickshell.nix).
{ config, lib, pkgs, ... }:
let
  home = config.home.homeDirectory;
  stateRel = ".local/state/skwd-theme"; # also hard-coded in the raw app configs
  templatesDir = "${config.xdg.configHome}/skwd-wall-v2/matugen/templates";
  configJson = "${config.xdg.configHome}/skwd-wall-v2/config.json";

  # Used only for seeded fallback files (first login, before skwd has run).
  fallbackPalette = {
    error_container = "#3b1f2a";
    background = "#1a1b26";
    on_background = "#c0caf5";
    surface = "#171b34";
    on_surface = "#c5ccef";
    surface_variant = "#1d1f30";
    on_surface_variant = "#a6adc8";
    surface_container = "#1d1f30";
    surface_container_low = "#191c30";
    surface_container_high = "#313244";
    surface_container_highest = "#41435a";
    primary = "#8caff0";
    on_primary = "#181825";
    primary_container = "#303c60";
    on_primary_container = "#e0e5ff";
    secondary = "#91a2ff";
    secondary_container = "#2a3150";
    on_secondary_container = "#e0e5ff";
    tertiary = "#c4a7e7";
    tertiary_container = "#3b3660";
    outline = "#585b70";
    outline_variant = "#383b50";
    error = "#f7768e";
    on_error = "#181825";
    shadow = "#000000";
    ansi_red = "#ff6e9c";
    ansi_green = "#7ee8a0";
    ansi_yellow = "#f1d576";
    ansi_blue = "#7aa2f7";
    ansi_magenta = "#bb9af7";
    ansi_cyan = "#7dcfff";
    ansi_red_bright = "#ff7eb6";
    ansi_green_bright = "#9ece6a";
    ansi_yellow_bright = "#e0af68";
    ansi_blue_bright = "#89b4fa";
    ansi_magenta_bright = "#c4a7e7";
    ansi_cyan_bright = "#89dceb";
  };

  renderFallback =
    name: text:
    let
      roles = builtins.attrNames fallbackPalette;
      from = lib.concatMap (r: [
        "{{colors.${r}.default.hex}}"
        "{{colors.${r}.default.hex_stripped}}"
      ]) roles;
      to = lib.concatMap (r: [
        fallbackPalette.${r}
        (lib.removePrefix "#" fallbackPalette.${r})
      ]) roles;
      out = builtins.replaceStrings from to text;
    in
    assert lib.assertMsg (!lib.hasInfix "{{" out)
      "skwd-theme: fallback for ${name} has a placeholder missing from fallbackPalette";
    pkgs.writeText "skwd-theme-fallback-${name}" out;

  hook =
    name: runtimeInputs: text:
    pkgs.writeShellApplication {
      name = "skwd-theme-${name}";
      inherit runtimeInputs text;
    };

  hooks = {
    mako = hook "mako" [ pkgs.mako ] "makoctl reload || true";
    btop = hook "btop" [ pkgs.procps pkgs.coreutils ] ''pkill -USR2 -u "$(id -u)" -x btop || true'';
    # GTK4/libadwaita apps follow this key; GTK3 apps keep gtk.theme.
    gtk-mode = hook "gtk-mode" [ pkgs.jq pkgs.glib ] ''
      scheme="''${XDG_CACHE_HOME:-$HOME/.cache}/skwd-wall-v2/scheme.json"
      mode=$(jq -r '.mode // empty' "$scheme" 2>/dev/null || true)
      case "$mode" in
        dark) want=prefer-dark ;;
        light) want=prefer-light ;;
        *) exit 0 ;;
      esac
      export GSETTINGS_SCHEMA_DIR="${pkgs.glib.getSchemaPath pkgs.gsettings-desktop-schemas}"
      export GIO_EXTRA_MODULES="${pkgs.dconf.lib}/lib/gio/modules"
      key="org.gnome.desktop.interface color-scheme"
      # shellcheck disable=SC2086
      [ "$(gsettings get $key)" = "'$want'" ] || gsettings set $key "$want"
    '';
  };

  # output: relative to $HOME. livePreview: re-render while browsing the picker.
  apps = [
    { name = "quickshell"; template = "quickshell-theme.json"; output = "${stateRel}/quickshell.json"; livePreview = true; }
    { name = "niri"; template = "niri-theme.kdl"; output = "${stateRel}/niri.kdl"; livePreview = true; }
    { name = "wezterm"; template = "wezterm-theme.lua"; output = "${stateRel}/wezterm.lua"; livePreview = true; }
    { name = "btop"; template = "btop-theme.theme"; output = ".config/btop/themes/skwd-managed.theme"; livePreview = true; }
    { name = "mako"; template = "mako-theme.conf"; output = "${stateRel}/mako.conf"; livePreview = false; }
    { name = "fuzzel"; template = "fuzzel-theme.ini"; output = "${stateRel}/fuzzel.ini"; livePreview = false; }
    { name = "foot"; template = "foot-theme.ini"; output = "${stateRel}/foot.ini"; livePreview = false; }
    # omp watches its active custom theme file; config.yml selects "skwd".
    { name = "omp"; template = "omp-theme.json"; output = ".omp/agent/themes/skwd.json"; livePreview = true; }
  ];

  opacity = pkgs.callPackage ./opacity.nix { };

  cosmicTheme = pkgs.callPackage ../../pkgs/skwd-cosmic-theme { };
  style = builtins.fromJSON config.xdg.configFile."desktop-style/style.json".text;
  # skwd-wall's scheme.json shape, from the fallback palette (first login).
  cosmicFallbackScheme = pkgs.writeText "skwd-cosmic-fallback-scheme.json" (builtins.toJSON {
    mode = "dark";
    colors = lib.mapAttrs (_: color: { default = { inherit color; }; }) fallbackPalette;
  });
  cosmicThemeCommand = lib.escapeShellArgs [
    (lib.getExe cosmicTheme)
    "--fallback-scheme" "${cosmicFallbackScheme}"
    "--font" style.fonts.text
    # Neutral folders: the accent changes with every wallpaper.
    "--icon-theme" "Cosmic"
    "--radius" (toString style.cornerRadius)
    "--control-radius" (toString style.controlRadius)
    "--gap" (toString style.gaps)
  ];

  # Seeded until skwd-theme-opacity first runs; mako and fuzzel reject a
  # config whose include is missing. 0.85 opacity = alpha d9.
  opacityFallbacks =
    let
      surface = lib.removePrefix "#" fallbackPalette.surface;
    in
    {
      "opacity.json" = ''{"opacity":0.85}'';
      "foot-alpha.ini" = "[colors-dark]\nalpha=0.85\n[colors-light]\nalpha=0.85";
      "fuzzel-alpha.ini" = "[colors]\nbackground=${surface}d9";
      "mako-alpha.conf" = "background-color=#${surface}d9";
    };

  seedOpacity = file: text: ''
    if [ ! -e ${lib.escapeShellArg "${home}/${stateRel}/${file}"} ]; then
      run install -Dm644 ${pkgs.writeText "skwd-theme-fallback-${file}" "${text}\n"} ${lib.escapeShellArg "${home}/${stateRel}/${file}"}
    fi
  '';

  hookPath = name: "skwd-theme/hooks/${name}.sh";
  reloadFor = name: if hooks ? ${name} then "~/.config/${hookPath name}" else "";

  integrations =
    map (a: {
      inherit (a) name template livePreview;
      output = "~/${a.output}";
      reload = reloadFor a.name;
    }) apps
    ++ [
      { name = "gtk-mode"; template = ""; output = ""; reload = reloadFor "gtk-mode"; livePreview = false; }
    ];

  wantedJson = pkgs.writeText "skwd-integrations.json" (builtins.toJSON integrations);
  initialJson = pkgs.writeText "skwd-config.json" (builtins.toJSON { inherit integrations; });
  jq = "${pkgs.jq}/bin/jq";
  systemctl = "${pkgs.systemd}/bin/systemctl";

  seedApp = a: ''
    if [ ! -e ${lib.escapeShellArg "${templatesDir}/${a.template}"} ]; then
      run install -Dm644 ${./templates + "/${a.template}"} ${lib.escapeShellArg "${templatesDir}/${a.template}"}
      skwdChanged=1
    fi
    if [ ! -e ${lib.escapeShellArg "${home}/${a.output}"} ]; then
      run install -Dm644 ${renderFallback a.name (builtins.readFile (./templates + "/${a.template}"))} ${lib.escapeShellArg "${home}/${a.output}"}
      skwdChanged=1
    fi
  '';
in
{
  xdg.configFile = lib.mapAttrs' (
    name: drv: lib.nameValuePair (hookPath name) { source = "${drv}/bin/skwd-theme-${name}"; }
  ) hooks;

  home.packages = [ opacity cosmicTheme ]; # run by hand to re-measure / re-theme

  # skwd-wall rewrites scheme.json and last-wallpaper.json on every apply.
  systemd.user.paths.skwd-theme-opacity = {
    Unit.Description = "Re-measure wallpaper opacity when skwd-wall applies a wallpaper";
    Path = {
      PathChanged = [
        "%h/.cache/skwd-wall-v2/scheme.json"
        "%h/.cache/skwd-wall-v2/last-wallpaper.json"
      ];
      Unit = "skwd-theme-opacity.service";
    };
    Install.WantedBy = [ "default.target" ];
  };

  systemd.user.services.skwd-theme-opacity = {
    Unit.Description = "Set terminal/bar/launcher opacity from the current wallpaper";
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe opacity;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # COSMIC theme: after the palette or the measured opacity changes.
  systemd.user.paths.skwd-theme-cosmic = {
    Unit.Description = "Rebuild the COSMIC theme when the wallpaper palette or opacity changes";
    Path = {
      PathChanged = [
        "%h/.cache/skwd-wall-v2/scheme.json"
        "%h/${stateRel}/opacity.json"
      ];
      Unit = "skwd-theme-cosmic.service";
    };
    Install.WantedBy = [ "default.target" ];
  };

  systemd.user.services.skwd-theme-cosmic = {
    Unit.Description = "Write the COSMIC theme (COSMIC Files) from the wallpaper palette";
    Service = {
      Type = "oneshot";
      ExecStart = cosmicThemeCommand;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  home.activation.skwdTheme = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    skwdChanged=
    ${lib.concatMapStrings seedApp apps}
    ${lib.concatStrings (lib.mapAttrsToList seedOpacity opacityFallbacks)}

    skwdCfg=${lib.escapeShellArg configJson}
    if [ -L "$skwdCfg" ]; then
      warnEcho "skwd-theme: $skwdCfg is a symlink; skwd-wall needs a writable file. Not touching it."
    elif [ ! -e "$skwdCfg" ]; then
      run install -Dm644 ${initialJson} "$skwdCfg"
      skwdChanged=1
    elif ! skwdIntegrations=$(${jq} -r --slurpfile want ${wantedJson} '
        if type != "object" then error("not an object") else . end
        | (.integrations // []) as $have
        | if ($have | type) != "array" then error("integrations is not an array") else . end
        | [$have[] | select(
            ((.name? | strings) // "" | ascii_downcase) as $name
            | $name != "ironbar" and $name != "quickshell"
          )] as $keep
        | [$keep[] | (.name? | strings) // "" | ascii_downcase] as $names
        | ($keep + [$want[0][] | select(
            (.name | ascii_downcase) as $name
            | any($names[]; . == $name) | not
          )]) as $next
        | if .integrations == $next then "" else ($next | tojson) end
      ' "$skwdCfg" 2>/dev/null); then
      warnEcho "skwd-theme: $skwdCfg is not valid skwd JSON; leaving it alone."
    elif [ -n "$skwdIntegrations" ]; then
      if [[ -v DRY_RUN ]]; then
        echo "Would update skwd-wall integrations: $skwdIntegrations"
      else
        skwdTmp=$(mktemp "$skwdCfg.XXXXXX")
        ${jq} --argjson integrations "$skwdIntegrations" '.integrations = $integrations' \
          "$skwdCfg" > "$skwdTmp"
        chmod --reference="$skwdCfg" "$skwdTmp"
        mv "$skwdTmp" "$skwdCfg"
      fi
      skwdChanged=1
    fi

    if [ -n "$skwdChanged" ] \
      && XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
         ${systemctl} --user is-active --quiet graphical-session.target; then
      XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
        run ${systemctl} --user try-restart skwd-walld.service \
        || warnEcho "skwd-theme: could not restart skwd-walld.service"
    fi
  '';
}
