{ pkgs, shell }:

# Game mode stops the shell's animations, all of them, as lowMemory does:
# every length an animation takes reads 0 while it's on, and what it was
# when it's off again, with the animation scale of the settings untouched
# (home/caelestia.nix: stillPlugin, and caelestia-game-mode/StillAnims.qml).
# Before, only the animations that took the default length of three shared
# components stopped; one given a length of its own kept moving. And the
# bar's popouts, a tray icon's menu among them, kept moving once one had
# been turned into a window: their length was a copy, made then.
#
#   nix build .#checks.x86_64-linux.game-mode-animations -L
#
# `shell` is the caelestia shell as a machine has it, patches and all. The
# test runs it with one file changed, the one it starts
# (game-mode-animations/shell.qml), which turns game mode on and off and
# reads the lengths each time. No desktop and no screen: the window opens
# in a compositor that draws nowhere.
let
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./game-mode-animations/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });
in
pkgs.runCommand "game-mode-animations-test"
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

    status=0
    timeout 120 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
      ${rig}/bin/caelestia-shell >shell.log 2>&1 || status=$?
    kill "$weston" 2>/dev/null || true

    grep -E 'LENGTHS|RESULT' shell.log | sed 's/^.*qml[^:]*: //'
    if [ "$status" -ne 0 ] || ! grep -q 'RESULT ok' shell.log; then
      echo "The shell ended with status $status; its log:" >&2
      cat shell.log >&2
      exit 1
    fi
    touch $out
  ''
