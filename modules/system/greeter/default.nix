# Graphical greetd greeter: ./shell.qml drawn by Quickshell inside a private
# niri instance. Wired up as greetd's default_session in ../desktop.nix.
#
#   greetd -> quickshell-greeter (this wrapper, as the `greeter` user)
#               -> niri -c greeter.kdl
#                    -> spawn-at-startup: quickshell-greeter-session
#                         quickshell -p <shell.qml>; on exit 0 touch $state/ok
#                         niri msg action quit
#             niri gone: $state/ok present -> exit (greetd starts niri-session)
#                        otherwise         -> exec tuigreet (text fallback)
#
# Quickshell exits 0 only after greetd accepted the session (Greetd.launch);
# a QML load error exits non-zero, a crash dies by signal, and if niri itself
# cannot start nothing touches the marker. All of those land on tuigreet
# instead of a black screen or a restart loop.
#
# The greeter user's home is /var/empty, so every XDG dir points into a
# per-run directory under $XDG_RUNTIME_DIR.
{
  lib,
  writeShellApplication,
  writeText,
  coreutils,
  niri,
  quickshell,
  systemd,
  tuigreet,
  # Directory holding shell.qml.
  configDir ? lib.fileset.toSource {
    root = ./.;
    fileset = ./shell.qml;
  },
}:
let
  session = writeShellApplication {
    name = "quickshell-greeter-session";
    runtimeInputs = [
      coreutils
      niri
      quickshell
      systemd
    ];
    # niri hands spawned programs /dev/null for output; send Quickshell's log
    # to the journal instead (systemd-cat execs it, so its exit code stays).
    text = ''
      if systemd-cat --identifier=quickshell-greeter quickshell -p ${configDir}; then
        touch "$QS_GREETER_STATE/ok"
      fi
      niri msg action quit --skip-confirmation
    '';
  };

  # Output names/scales/positions as niri lays them out in the user session:
  # external HDMI-A-1 (1920x1080) on the left, the laptop panel to its right.
  niriConfig = writeText "quickshell-greeter-niri.kdl" ''
    input {
        keyboard {
            numlock
        }
    }

    output "eDP-1" {
        scale 1.25
        position x=1920 y=0
    }

    output "HDMI-A-1" {
        scale 1
        position x=0 y=0
    }

    cursor {
        hide-when-typing
        hide-after-inactive-ms 3000
    }

    layout {
        background-color "#08080b"
    }

    gestures {
        hot-corners {
            off
        }
    }

    hotkey-overlay {
        skip-at-startup
    }

    animations {
        off
    }

    xwayland-satellite {
        off
    }

    spawn-at-startup "${lib.getExe session}"
  '';
in
writeShellApplication {
  name = "quickshell-greeter";
  runtimeInputs = [
    coreutils
    niri
    systemd
  ];
  text = ''
    state=
    fallback() {
      if [[ -n $state ]]; then rm -rf "$state" || true; fi
      echo "quickshell-greeter: graphical greeter failed, falling back to tuigreet" \
        | systemd-cat --identifier=quickshell-greeter --priority=warning || true
      exec ${lib.getExe tuigreet} --cmd niri-session
    }

    state=$(mktemp -d "''${XDG_RUNTIME_DIR:-/tmp}/quickshell-greeter.XXXXXX") || fallback
    export QS_GREETER_STATE=$state
    export XDG_CACHE_HOME=$state/cache XDG_CONFIG_HOME=$state/config
    export XDG_DATA_HOME=$state/data XDG_STATE_HOME=$state/state

    # Logs go to the journal (identifier quickshell-greeter), not the VT.
    systemd-cat --identifier=quickshell-greeter niri -c ${niriConfig} || true

    if [[ -e $state/ok ]]; then
      rm -rf "$state"
      exit 0
    fi
    fallback
  '';
}
