{ pkgs, shell, lowEndShell, lowEndHyprland }:

# Game mode holds off the extras of the settings window's Fun page, as a
# low-end PC does, where it's always on: here the music bars on the
# desktop, with their setting left as it is (the clock and the windows'
# effects are in tests/desktop-boot.nix). On a low-end PC the page can't be
# opened either, and Hyprland's config has none of the windows' effects.
# The insides of the panels stay round: it's the windows, the screen's
# frame and the panels' own outline that game mode squares, the ones that
# cost something to draw round.
#
#   nix build .#checks.x86_64-linux.game-mode-extras -L
#
# `shell` is the caelestia shell as a machine has it, patches and all,
# `lowEndShell` as one with `lowMemory` has it, and `lowEndHyprland` that
# one's hypr-user.lua. The test runs each shell with one file changed, the one it starts
# (game-mode-extras/shell.qml). No desktop and no screen: the window opens
# in a compositor that draws nowhere.
let
  rig = shell: shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./game-mode-extras/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });
in
pkgs.runCommand "game-mode-extras-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused ]; }
  ''
    export HOME=$PWD/home XDG_RUNTIME_DIR=$PWD/run
    export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
    mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR/caelestia"
    chmod 700 "$XDG_RUNTIME_DIR"

    weston --backend=headless --socket=wl-test --idle-time=0 >weston.log 2>&1 &
    weston=$!
    for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done
    export WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software

    look() { # <the shell> <1 for a low-end PC's>
      status=0
      LOW_END=$2 timeout 120 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
        "$1"/bin/caelestia-shell >shell.log 2>&1 || status=$?
      echo "== low-end PC: $2"
      grep -E 'CHECK|RESULT' shell.log | sed 's/^.*qml[^:]*: //'
      if [ "$status" -ne 0 ] || ! grep -q 'RESULT ok' shell.log; then
        echo "The shell ended with status $status; its log:" >&2
        cat shell.log >&2
        exit 1
      fi
    }
    look ${rig shell} 0
    look ${rig lowEndShell} 1
    kill "$weston" 2>/dev/null || true

    if grep -nE 'succubios/effects|motion_blur|wobble' ${pkgs.writeText "hypr-user.lua" lowEndHyprland}; then
      echo "A low-end PC's Hyprland still has the windows' effects." >&2
      exit 1
    fi
    touch $out
  ''
