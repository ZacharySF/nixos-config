<!-- The banner is drawn by art/ in github.com/ZacharySF/ZacharySF. -->
<p align="center">
  <picture><source media="(max-width: 600px)" srcset="docs/assets/banner-phone.svg"><img src="docs/assets/banner.svg" width="100%" alt="nixos-config: my whole laptop, in one flake. A small map runs from flake.nix to two hosts, xelo-nixos-main and xelo-nixos, each of which only switches when the drive's UUID matches: internal or external. Along the bottom, one band of teal to pale green dither runs through eight blocks, everything the wallpaper recolours: bar, windows, terminals, launcher, alerts, monitor, files and agent."></picture>
</p>

<p align="center">
  My laptop, written down: the system, the desktop, and most apps' settings.<br>
  Change a file, run one command, and the machine matches it.<br>
  If that breaks something, the version before it is one reboot away.
</p>

<p align="center">
  <a href="#use-it"><b>Use it</b></a> ·
  <a href="#two-installs-one-laptop">Two installs</a> ·
  <a href="#a-look-around">A look around</a> ·
  <a href="#set-it-up">Set it up</a> ·
  <a href="#whats-not-in-here">What's not in here</a> ·
  <a href="#reference">Reference</a>
</p>

## What this is

My setup used to live in four half-finished copies: `~/.dotfiles`, `/etc/nixos`, `/etc/nixos/.dotfiles` and a separate home-manager. None of them agreed, and the one that was supposed to build the system didn't.

Now there's one flake. It covers the bootloader, the desktop, the terminals and what git calls me, and every input is pinned, so moving to a new laptop is a clone, a few local edits and a rebuild. Each file is short and looks after one thing.

<table>
  <tr><td><b>Desktop</b></td><td><a href="https://github.com/niri-wm/niri">Niri</a>, where windows scroll sideways, under a <a href="https://quickshell.org">Quickshell</a> bar</td></tr>
  <tr><td><b>Terminals</b></td><td>WezTerm (<code>Mod+Return</code>), foot and Tern</td></tr>
  <tr><td><b>Launcher, alerts, lock</b></td><td>fuzzel (<code>Mod+Tab</code>), mako and hyprlock (<code>Super+Alt+L</code>)</td></tr>
  <tr><td><b>Files and browser</b></td><td>COSMIC Files, and Firefox (<code>Mod+T</code>)</td></tr>
  <tr><td><b>Underneath</b></td><td>systemd-boot, the latest kernel, PipeWire, NetworkManager, Docker, a firewall that says no by default</td></tr>
</table>

Press `Mod+Shift+/` in a session for the main shortcuts. All of them are in [`home/niri/config.kdl`](home/niri/config.kdl).

## Use it

| To… | Run |
| --- | --- |
| apply what you changed | `rebuild` |
| try it until the next reboot | `rebuild-test` |
| check that it builds, and change nothing | `rebuild-check` |
| update everything | `update`, then `rebuild` |
| update only omp, the coding agent | `nix flake update oh-my-pi --flake ~/nixos-config`, then `rebuild` |
| go back a version | reboot and pick it in the boot menu, or `sudo nixos-rebuild switch --rollback` |
| tidy the Nix files | `nixfmt` |
| free disk space, keeping old versions | `nix-collect-garbage` (old versions are pruned weekly) |

To change something, edit the file under `modules/` or `home/`, run `rebuild`, and commit. The short commands are aliases in [`home/shell.nix`](home/shell.nix).

<br>

## Two installs, one laptop

There are two NixOS installs on this machine: one on the internal drive beside Windows, one on an external drive. On September 24, 2026 I switched to the wrong one, and the desktop I was using dropped into emergency mode.

So now [every switch checks the disks first](modules/system/boot.nix). It compares the drives that are mounted with the ones that host expects, and stops before it touches the running system or the bootloader:

```
Refusing to activate xelo-nixos: / must have UUID …
Select the flake host for the mounted installation.
```

If you see that, run the right host's command straight after, because Nix may already have recorded the wrong build as the newest version. Older versions in the boot menu don't have the check.

| Host | Drive | What it is |
| --- | --- | --- |
| `xelo-nixos-main` | internal | the everyday one, sharing a boot partition with Windows |
| `xelo-nixos` | external | its own root, boot and swap |

The aliases above pick the right host by themselves. By hand, on the internal drive, it's:

```sh
sudo nixos-rebuild switch --flake ~/nixos-config#xelo-nixos-main
```

Picking an older generation in the boot menu gets you back in, but it doesn't change which one boots next time. Once you're in, run that command to make the fixed version the default.

<br>

## A look around

<details>
<summary><b>Colours from the wallpaper.</b> Pick a picture, and the bar, windows, terminals and files follow it.</summary>

Each time skwd-wall applies a wallpaper it renders the templates registered in
`~/.config/skwd-wall-v2/config.json` → `integrations` into
`~/.local/state/skwd-theme/` (btop: `~/.config/btop/themes/skwd-managed.theme`).
The Nix-managed configs of Quickshell, Niri, WezTerm, mako, fuzzel, foot and btop
include those files; reload hooks live in `~/.config/skwd-theme/hooks/`. omp's
theme renders to `~/.omp/agent/themes/skwd.json`.

- Live: Quickshell, Niri focus ring, WezTerm, btop, mako, omp. Next open: fuzzel, foot.
- The palette scheme is skwd-wall's GUI setting (`theme.scheme` in its
  config.json); `content` follows the wallpaper's own hues, `monochrome` is grey
  for every wallpaper.
- omp uses the theme once selected: `omp config set theme.dark skwd` and
  `omp config set theme.light skwd` (config.yml is omp-owned, not Nix-managed).
- `gtk-mode` sets GTK4/libadwaita light/dark from the palette; GTK3 stays Adwaita-dark.
- Templates are copied into `~/.config/skwd-wall-v2/matugen/templates/` only if
  missing, so edits there survive rebuilds; delete one to get the repo version back.
- Activation adds missing integrations, replaces the managed Quickshell entry,
  and retires Ironbar. Other integrations and saved wallpaper profiles are preserved.
- Re-render without changing wallpaper: `skwd-helm retheme`.
- Quickshell watches its palette JSON and applies changes without a reload hook.

Transparency follows the wallpaper as well. The `skwd-theme-opacity.path` user
unit runs `skwd-theme-opacity` whenever skwd-wall rewrites `scheme.json` or
`last-wallpaper.json` in `~/.cache/skwd-wall-v2/`. It measures the wallpaper's
brightness and detail and picks one opacity between 0.70 (dark, calm) and 0.92
(bright, busy); windows are never fully opaque. It writes `opacity.json`
(WezTerm window and cell backgrounds, Quickshell panels) plus `foot-alpha.ini`,
`fuzzel-alpha.ini` and `mako-alpha.conf`, which those configs include after
their colours. Run `skwd-theme-opacity` by hand to re-measure.

COSMIC Files cannot use a colour template: COSMIC apps read a fully built theme
from `~/.config/cosmic`. The `skwd-theme-cosmic.path` unit runs
`skwd-cosmic-theme` whenever `scheme.json` or `opacity.json` changes. It feeds
the palette and opacity through COSMIC's own `ThemeBuilder` and writes the built
theme, the light/dark mode and toolkit settings (font, radii and gaps from
`~/.config/desktop-style/style.json`, Cosmic icons, no minimize button). Open
windows re-theme live; niri blurs behind the frosted window. The tool is pinned
to the libcosmic revision cosmic-files is built with; after a nixpkgs update,
`nix flake check` (`skwd-cosmic-theme-libcosmic`) names the revision to set in
`pkgs/skwd-cosmic-theme/Cargo.toml` if they drift.

</details>

<details>
<summary><b>The bar.</b> Sound, network, battery and memory behind a click, and names for agent windows.</summary>

- Click the speaker for output/input devices and application mixers.
- Middle-click or right-click the speaker to toggle output mute.
- Scroll the speaker to change output volume in 5% steps, capped at 100%.
- Click network status for Wi-Fi and Bluetooth controls.
- Click the battery for charge estimates, health and charge history.
- Click the health icon for CPU, memory and temperature history. Drag **omp memory
  limit** there to set how much RAM all omp sessions and their tools may keep
  together. It applies at once and survives reboots; the default (45%) is in
  `home/omp.nix`. Above it the kernel compresses what they are not using, so a
  session left idle may take a moment to wake. If they still reach 70%, the
  kernel kills the largest tool, not the session. Sleep mode raises both limits
  until you switch back.
- The laptop or moon is omp's work or sleep mode, see below.
- `Ctrl+P` in an omp window names it; while that window is focused the bar shows
  the name instead of the app name. An empty name removes it. The name lasts
  until that omp quits. omp's own `Ctrl+P` (cycle role models, a no-op with one
  role) is unbound in `home/omp/keybindings.yml`; `Alt+P` still picks a model.
- The application dot opens Fuzzel.
- The GitHub icon replaces the workspace strip and opens https://github.com/zacharysf.
- Bluetooth status and the Blueman tray button are hidden; Bluetooth controls remain in the network popup.

The bar is vendored from [nunera/quickshell-bar](https://github.com/nunera/quickshell-bar)
at revision `a6787668c2deb891e59a7eea0140aa7dc8f7d1c4`.
`home/quickshell.nix` sets its height to 25 logical pixels (upstream: 34),
with uniform 16-pixel icons, 12-pixel text and a 6-pixel screen-edge gap;
the battery percentage stays visible beside its icon. No Steam launcher or
package is added. The launcher opens Fuzzel; mako continues handling notifications.
Host-specific upstream scratchpad, tablet, display-layout and power-profile
controls are omitted because their helper services are not installed here.

Edit `home/quickshell/` and rebuild. Home Manager restarts the bar when QML
changes; palette and geometry changes are watched live.

For changes to survive reboot, first merge the working branch into
`~/nixos-config`, then run the `sudo nixos-rebuild switch` command under
[Two installs, one laptop](#two-installs-one-laptop). Running a Home Manager generation's `activate` script alone
only changes the current user environment: booting the saved NixOS generation
re-applies its own Home Manager configuration and can restore the previous bar.

Restart manually with:

```sh
systemctl --user restart quickshell-bar.service
```

Run the battery label, omp window name, omp memory slider, omp mode button, omp
launcher and omp mode regressions with:

```sh
BAR_NOTIFICATIONS=0 qs -p home/quickshell/battery-check.qml
env -u NIRI_SOCKET BAR_NOTIFICATIONS=0 qs -p home/quickshell/omp-name-check.qml
BAR_NOTIFICATIONS=0 qs -p home/quickshell/omp-limit-check.qml
BAR_NOTIFICATIONS=0 qs -p home/quickshell/omp-mode-check.qml
bash home/omp/memory-cap-test.sh
python3 home/omp/mode-test.py
```

After an omp update, test `Ctrl+P` and the queue against the new version with:

```sh
nix build .#checks.x86_64-linux.omp-window-name .#checks.x86_64-linux.omp-job-queue
```

</details>

<details>
<summary><b>Work and sleep mode.</b> Every agent's tests wait in one line, so the laptop stays usable.</summary>

Click the laptop in the bar to switch, or run `omp-mode work` / `omp-mode sleep`.
`omp-mode` alone shows who waits. A reboot always starts in work mode.

- **Work** (laptop): for when you are at the computer. What omp starts (tests,
  builds, browsers) only gets the four small cores, only while nothing else wants
  them, and 30% of the RAM. The four big cores stay free, so audio does not drop out.
- **Sleep** (moon): for when you are away. It gets every core and 65% of the RAM, and
  the desktop may be slow. Keep the lid open: closing it suspends the laptop.

In both modes the tests and builds of all omp windows wait in one line. The next one
starts once the running ones leave room (they use less than half of their cores in work
mode, three quarters in sleep mode, and RAM is not short), or after 10 minutes. Waiting
does not count toward a command's timeout. Esc cancels a waiting command; a message to
its chat starts it in the background, so the chat can answer. The number beside the
icon counts who waits.

`home/omp/mode.py` moves what a chat starts into `omp-jobs.slice` and runs the queue;
`home/omp/job-queue.ts` makes omp ask it for a turn. The limits are in `home/omp.nix`.
Commands that count as heavy are listed in `job-queue.ts`. Everything else still gets
the limits, it just does not wait. Nix builds run outside omp and have the same low
priority (`modules/system/nix.nix`).

</details>

<details>
<summary><b>See-through Firefox.</b> Glass behind the page, with the text left solid.</summary>

`home/desktop.nix` manages the default profile's Linux transparency preferences,
`userChrome.css`, `userContent.css`, and the hash-pinned Zen Internet 3.2.0 add-on.
The active profile is `~/.mozilla/firefox/default`. Keep **System theme — auto**
enabled; opaque themes cover the glass effect. Restart Firefox after changing CSS.
Adjust `--ft-tint` in `userChrome` to change the current 35% dark tint.

Zen Internet is pinned to the toolbar. Its runtime settings and downloaded styles
remain in the profile rather than being reset on each rebuild: **Global Styling**,
**Auto Update**, and **Force Styling** are enabled. On a new profile, click
**Refetch latest styles** once and enable Force Styling. Use **Skip Forcing for
this Site** if a website becomes unreadable. The older Transparent Zen add-on was
disabled, not deleted, to avoid conflicting styles.

`home/niri/config.kdl` enables native background blur for Firefox only, with
`draw-border-with-background false` so the focus ring does not fill the window.
This uses niri 26.04's built-in blur; no compositor fork or whole-window opacity
rule is needed, so text and images stay opaque. Firefox's restricted pages
(including Settings, AMO, and the PDF viewer) are not restyled by the add-on.

The pre-change preferences and desktop configuration are backed up under
`~/.local/state/firefox-transparency-backup/20261016-134443/`.

</details>

<details>
<summary><b>Tern.</b> A closed-beta terminal, packaged and made transparent.</summary>

`pkgs/tern/default.nix` packages the supplied **0.9.8** Linux x86_64 archive,
patches its native library paths, and supplies `gdbus` for desktop portals.
Import the closed-beta download before building:

```sh
nix-store --add-fixed sha256 ~/downloads/Tern-0.9.8-linux-x86_64.tar.gz
```

The launcher defaults **only Tern** to `WGPU_BACKEND=vulkan`. On this Intel
laptop its default OpenGL renderer reports “no transparent swapchain” and
ignores background transparency. An explicit `WGPU_BACKEND` still overrides
the package default. The Niri rule for `so.stencil.tern` blurs behind the
window, removes the opaque focus-ring backing, and uses 12px rounded corners.
It does not lower whole-window opacity, so text stays opaque.

Tern keeps editable appearance preferences in `~/.config/tern/settings.json`.
The applied look uses `dark-catppuccin`, the `Float` interface layout, Clear
material, opacity `50`, JetBrainsMono Nerd Font at `14`, line-height adjustment
`12%`, padding `18` horizontally and `14` vertically, and pane headers only
when split. The original preferences are backed up beside it as
`settings.before-appearance.json`.

For an app-only update, build this package with the pinned nixpkgs and install
its store path with `nix profile add`; existing launchers should use the packaged
`tern`, not the original Downloads binary. Upgrades are managed through Nix
because the package store is read-only. Appearance settings remain user-editable.

</details>

<details>
<summary><b>Recording and sharing the screen.</b> Hardware encoding, and a picker for one window.</summary>

Screensharing (Firefox, Chromium, Discord, Zoom) uses niri's ScreenCast portal;
niri shows its own screen/window picker.

`modules/system/screen-recording.nix` installs GPU Screen Recorder, its GTK
front-end (**GPU Screen Recorder** in Fuzzel), and `intel-media-driver`, which
provides hardware H.264/HEVC/AV1 encoding on the Arc iGPU. The `gsr-kms-server`
setcap wrapper allows direct monitor capture without a password prompt.

```sh
# whole laptop screen, 60 fps, system audio + mic as separate tracks; Ctrl+C stops
gpu-screen-recorder -w eDP-1 -f 60 -k hevc -a default_output -a default_input -o ~/videos/take.mp4
```

`-w portal` opens niri's picker to record one window. Use `-k h264` when an
editor or upload site rejects HEVC. `gpu-screen-recorder --list-capture-options`
and `--list-audio-devices` show the available sources.

</details>

<details>
<summary><b>Dictation.</b> Hold Left Ctrl and Left Alt, and talk.</summary>

The package pins Wispr Flow **1.6.1209**, Linux packaging **1.0.5**, and helper
**0.1.3**. The helper discovers keyboards connected after startup and avoids
leaving modifiers stuck after paste. The configured push-to-talk shortcut is
**Left Ctrl + Left Alt**.

`pkgs/wispr-flow/niri-terminal-paste.patch` uses niri's read-only `FocusedWindow`
socket request at paste time: known terminals receive **Ctrl+Shift+V**; other
applications keep **Ctrl+V**. It does not change niri configuration or terminal
keybindings. The pinned helper build runs its regression suite, including the
terminal/non-terminal and missing-focus cases.

For an app-only update without activating the rest of NixOS, build the package
with the flake's pinned nixpkgs and install the resulting store path with
`nix profile add`. This user-profile copy takes precedence over the system copy.
After a normal system rebuild includes the same repair, remove that temporary
copy with `nix profile remove wispr-flow` so future system updates take effect.

</details>

<details>
<summary><b>Private dictation.</b> Press <code>Mod+BackSpace</code> and talk; no audio leaves the laptop.</summary>

[hark](https://github.com/nunera/hark) also types what you say into the focused
window, but transcribes it on this laptop, so no audio leaves it. Press
**Mod+BackSpace**, talk, and press it again. Until that second press the
microphone stays open. It only understands English.

```sh
hark doctor                    # checks niri, keyboard, microphone, devices, daemon
journalctl --user -u hark -f   # what it is doing
```

Text appears while you speak, and the second press replaces it with a more
accurate transcript. Both run on the GPU; `home/hark.nix` says why not on the
NPU. Switching windows meanwhile stops it. If it ignores quiet speech, add
`extraArgs = [ "--speech-threshold" "0.004" ];` there (the default is 0.008).

After updating hark or niri, check that the key still types:

```sh
nix build .#checks.x86_64-linux.hark
```

</details>

<details>
<summary><b>Roblox.</b> It runs through Sober, from Flathub.</summary>

`modules/system/flatpak.nix` enables Flatpak and registers Flathub system-wide.
Roblox has no Linux client and its Windows client fails under Wine, so it runs
through **Sober**, which Flathub distributes:

```sh
flatpak install --user flathub org.vinegarhq.Sober
flatpak run org.vinegarhq.Sober
```

</details>

<details>
<summary><b>iPhone and iPad apps.</b> Impactor signs them and installs them over USB.</summary>

`modules/system/impactor.nix` installs Impactor (**Impactor** in Fuzzel), which
signs `.ipa` files with an Apple account and installs them over USB, and
`plumesign`, the same thing for the terminal. It also enables `usbmuxd`, without
which no iPhone ever appears. With a free Apple account an installed app stops
opening after 7 days unless Impactor refreshes it.

The official 2.7.3 release can no longer sign in, and upstream is archived, so
`pkgs/impactor/sign-in.patch` fixes that here. Signing in takes a few seconds
longer whenever Apple refuses the Mac it signs in as (error -29004) and Impactor
registers another. If that error is shown, Apple refused eight in a row: wait a
few minutes and try again. If sign-in fails with HTTP 403 or 503, Apple has
changed something; `pkgs/impactor/default.nix` says where to look for a fix. The
maintained alternative is [iloader](https://github.com/nab138/iloader).

After changing the package, check the sign-in without an account:

```sh
nix build .#checks.x86_64-linux.impactor-sign-in
```

</details>

<details>
<summary><b>A toolchain for each project.</b> It loads when you enter the folder and leaves when you do.</summary>

`dev.nix` gives you a solid global toolchain (C/C++, Rust via `rustup`, a Python
scientific stack, Verilator/Yosys/GTKWave, QEMU). For anything project-specific,
**don't** add to `dev.nix`. Use a project flake instead:

```sh
cd my-project
nix flake init -t github:nix-community/nix-direnv   # or write flake.nix by hand
echo "use flake" > .envrc && direnv allow
```

`direnv` + `nix-direnv` are already enabled, so the project's toolchain loads
when you `cd` in and unloads when you leave. This keeps global state small and
each project reproducible on its own.

</details>

<details>
<summary><b>The session, piece by piece.</b> Which program does what, and the login screen.</summary>

Intel laptop. Boots via systemd-boot, latest kernel. `greetd` runs a Quickshell
login screen (`modules/system/greeter`, falls back to `tuigreet` if it fails) that
starts a **Niri** (scrollable-tiling Wayland) session.
The session pieces are separate programs: **Quickshell** (bar), **fuzzel**
(launcher, `Mod+Tab`), **mako** (notifications), **hyprlock** via `lock-screen`
(`Super+Alt+L`; current skwd-wall wallpaper and a matching accent colour),
**WezTerm** (terminal, `Mod+Return`), **swaybg** (wallpaper). Audio is PipeWire,
networking is NetworkManager, Bluetooth is on. Docker is enabled. `nix-ld` lets
non-Nix binaries run. Firewall is default-deny.

Attaching, opening and saving files in an app also opens COSMIC Files, and so
does "Show in folder" (`modules/system/desktop.nix`). LibreOffice and KiCad draw
their own window and cannot be switched. niri's NixOS module would pick Nautilus
instead; `nix flake check` (`attach-dialog`) fails if an update brings that back.

New interactive Bash shells show Fastfetch with the configured image.
`home/shell.nix` selects `kitty-direct` graphics when `TERM_PROGRAM=tern`;
other terminals retain the iTerm image protocol in `home/fastfetch.jsonc`.

Full Niri keybindings: press `Mod+Shift+/` in the session, or read
`home/niri/config.kdl` (it is mostly the upstream default with a few tweaks:
startup apps, keyboard repeat rate, `Mod+T` → Firefox, `Mod+B` → bluetooth menu).

</details>

<br>

## Set it up

<details>
<summary><b>On this laptop, for the first time</b></summary>

```sh
# 1. build without switching, to be sure (the short commands only exist after step 2)
nixos-rebuild build --flake ~/nixos-config#xelo-nixos-main

# 2. switch
sudo nixos-rebuild switch --flake ~/nixos-config#xelo-nixos-main

# 3. one-time per-user bits (not managed by Nix on purpose)
rustup default stable
gh auth login
# Wallpaper is installed automatically at ~/pictures/wallpaper.jpg and ~/.config/background.

# 4. clean up the old scattered config (optional, after you've confirmed
#    the new setup works and rebooted once):
sudo rm -rf /etc/nixos/.dotfiles
rm -rf ~/.dotfiles ~/.config/home-manager
nix-channel --remove home-manager && rm -f ~/.nix-channels
rm -f ~/.gitconfig ~/.bashrc.backup          # now managed by home-manager
#   /etc/nixos/configuration.nix is now unused (flake builds ignore it), so you
#   can leave it or delete it.
```

Passwords are not in the repo. `xelo` already has one; set `aibox`'s with
`sudo passwd aibox` only if you want to log in as that sandbox user.

</details>

<details>
<summary><b>On a new machine</b></summary>

```sh
# on the new machine, after installing NixOS and getting online:
nix-shell -p git --run 'git clone https://github.com/ZacharySF/nixos-config ~/nixos-config'

# This example intentionally replaces the EXTERNAL host definition.
# For a separate machine, create a new host and flake output instead.
# Regenerate the hardware file for the selected host:
sudo nixos-generate-config --show-hardware-config \
  > ~/nixos-config/hosts/xelo-nixos/hardware-configuration.nix

# Tern is a closed beta, so Nix can't download it for you. Get the archive from
# https://tern.build/download and add it, or delete its line in home/desktop.nix:
nix-store --add-fixed sha256 Tern-0.9.8-linux-x86_64.tar.gz

# adjust hosts/xelo-nixos/default.nix if the hostname should change,
# then build:
sudo nixos-rebuild switch --flake ~/nixos-config#xelo-nixos

# before you reboot, unless you installed as xelo:
sudo passwd xelo
```

Then repeat the "one-time per-user bits" from the first-time steps above, and restore anything
that is deliberately outside version control (below).

</details>

<details>
<summary><b>Beside Windows</b></summary>

`hosts/xelo-nixos-main` preserves the internal installation's filesystem UUIDs,
Intel NPU support, and `xelo` UID 1001. It uses only internal swap. Both hosts
share the desktop and wallpaper. On the internal installation use:

```sh
sudo nixos-rebuild switch --flake ~/nixos-config#xelo-nixos-main
```

Its shell aliases derive their target from the NixOS host. The shared Windows ESP has a
five-second systemd-boot menu with at most two NixOS generations. Firmware boot
order is preserved. Choose the internal WD drive in the firmware boot menu;
systemd-boot detects Windows Boot Manager on the same ESP.

</details>

<details>
<summary><b>Keeping it up to date</b></summary>

```sh
update          # nix flake update: bumps flake.lock to latest nixpkgs etc.
rebuild-check   # make sure it still builds
rebuild         # apply
git commit -am "flake update $(date +%F)"
```

If an update breaks something, `git checkout flake.lock` and `rebuild` puts you
back.

OMP is pinned to **19.8.9** (upstream revision
`c6884ae630a67e6ab7d59ebdab70db0f51e171da`) in `flake.lock`.
After updating only its input, use `rebuild-check` to build the complete
`xelo-nixos-main` configuration without activation, then `rebuild` when ready
to activate it. The running `omp --version` changes only after activation.

</details>

<br>

## What's not in here

Left out on purpose:

- SSH keys (`~/.ssh`). There aren't any yet; make one per machine with `ssh-keygen`.
- GitHub tokens. `gh auth login` puts them in gnome-keyring.
- AmneziaVPN servers and logins (`~/.config/AmneziaVPN.ORG`). Import them in the app.
- Browser profiles, the Obsidian vault and the Spotify login
- The `~/axon` project, which is its own repository, and `~/axon-images`
- Virtual machine images (`*.qcow2`)

If you want encrypted secrets in the repository later, [sops-nix](https://github.com/Mic92/sops-nix) or [agenix](https://github.com/ryantm/agenix) can go in as a flake input.

<br>

## Reference

<details>
<summary><b>Layout</b></summary>

```
flake.nix                     inputs + both nixosConfigurations
flake.lock                    pinned versions of every input (commit this)

hosts/
  xelo-nixos-main/             internal NVMe installation, alongside Windows
    default.nix               hostname, UID, zram, small shared ESP settings
    hardware-configuration.nix internal filesystem and swap UUIDs
  xelo-nixos/
    default.nix               machine-specific: hostname, stateVersion, imports
    hardware-configuration.nix generated by nixos-generate-config (disks/CPU)

modules/system/               everything that needs root / affects all users
  default.nix                 imports all of the below
  nix.nix                     nix daemon settings, garbage collection, unfree
  boot.nix                    bootloader, kernel, firmware
  locale.nix                  timezone, locale, keymap
  networking.nix              NetworkManager, Bluetooth, SSH, AmneziaVPN, firewall
  audio.nix                   PipeWire
  desktop.nix                 Niri compositor + greetd login + portals + fonts
  attach-dialog-test.sh       attaching a file opens COSMIC Files (`nix flake check`)
  users.nix                   user accounts, docker, nix-ld
  packages.nix                the short list of system-wide packages
  wispr-flow.nix              Wispr Flow dictation + its uinput/input udev rule
  hark.nix                    GPU driver for hark dictation (home/hark.nix)
  screen-recording.nix        GPU Screen Recorder + Intel VA-API driver (iHD)
  flatpak.nix                 Flatpak + Flathub remote (for Sober / Roblox)
  impactor.nix                Impactor (installs iOS apps) + usbmuxd, which finds the iPhone

pkgs/wispr-flow/              Wispr Flow package (unofficial Linux port's AppImage)
pkgs/impactor/                Impactor built from source, with a working Apple sign-in
pkgs/skwd-cosmic-theme/       Rust tool: wallpaper palette -> COSMIC theme (COSMIC Files)

home/                         everything inside /home/xelo (home-manager)
  default.nix                 imports all of the below
  shell.nix                   bash, prompt, core CLI tools, direnv
  git.nix                     git identity + gh   <-- only personal data in repo
  desktop.nix                 GTK theme, cursor, XDG user dirs
  cosmic-files.nix            COSMIC Files (file manager) + default for folders and Qt dialogs
  niri/
    default.nix               installs config.kdl + Niri helper tools
    config.kdl                the actual Niri config (raw KDL, hand-editable)
  foot.nix                    terminal emulator (colours in Nix)
  quickshell.nix              Quickshell bar service and 25-pixel height
  quickshell/                 vendored nunera/quickshell-bar QML
  skwd-theme/                 app colours follow the skwd-wall wallpaper palette
    default.nix               integrations, reload hooks, fallbacks, config.json merge
    opacity.sh / opacity.nix  skwd-theme-opacity: background opacity from the wallpaper
    opacity-test.sh           its behaviour test (`nix flake check`)
    cosmic-test.sh            skwd-cosmic-theme's behaviour test (`nix flake check`)
    templates/                colour-only templates (copied once into skwd-wall)
  btop.nix                    system monitor config
  editors.nix                 vscode
  dev.nix                     quant + computer-architecture toolchain
  spicetify.nix               Spotify theming
  hark.nix                    hark dictation, transcribed on this laptop (`Mod+BackSpace`)
  hark-test.sh                the key types what was said (`nix flake check`)
  omp.nix                     omp, and how much of the machine it may use
  omp/                        its launcher, window names, work and sleep mode (mode.py, job-queue.ts)
```

`home/` contains the current Home Manager configuration, including Niri, Quickshell,
Foot, shell, GTK and Fastfetch settings. `home/wallpaper/wallpaper.jpg` is
installed at both original wallpaper paths. The root `configuration.nix` and
`.dotfiles/` and `legacy/home/` preserve the older configuration for reference; use the root flake
for builds and updates.

The `xelo-nixos` host describes the external drive; `xelo-nixos-main` describes
the internal drive. Always select the host matching the installation.

</details>

<details>
<summary><b>How the files find each other</b></summary>

```
flake.nix
 └─ hosts/<selected-host>/default.nix
     ├─ hardware-configuration.nix
     └─ modules/system/default.nix  ──► nix, boot, locale, networking,
     │                                   audio, desktop, users, packages
     └─ (home-manager module from flake.nix)
         └─ home/default.nix        ──► shell, git, niri, desktop, foot,
                                          quickshell, btop, editors, dev, spicetify
```

</details>
