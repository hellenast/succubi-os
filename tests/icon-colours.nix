{ pkgs, shell }:

# The shell draws some icons in its own colours (the bar's logo, the tray's,
# a notification's), and works out the icon's main colour for that. It did
# while another thread was still loading the same icon, which Qt's icons
# don't allow: now and then the shell crashed as it started, came back, and
# left Quickshell's window about the crash open. Now it waits for the icon
# (home/caelestia.nix: ColouredIcon.qml and NotifAvatar.qml).
#
#   nix build .#checks.x86_64-linux.icon-colours -L
#
# `shell` is the caelestia shell as a machine has it, patches and all. The
# test runs it with one file changed, the one it starts
# (icon-colours/shell.qml), which shows a few hundred icons: before, it
# crashed on every run. No desktop and no screen: the window opens in a
# compositor that draws nowhere.
let
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./icon-colours/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });
in
pkgs.runCommand "icon-colours-test"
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

    # A crash ends the test, instead of starting the shell again.
    export QS_DISABLE_CRASH_HANDLER=1
    export XDG_DATA_DIRS=${pkgs.papirus-icon-theme}/share:${pkgs.hicolor-icon-theme}/share
    ICONS=$(find ${pkgs.papirus-icon-theme}/share/icons/Papirus/64x64/apps/ -name '[a-z]*.svg' -printf '%f\n' \
      | grep -E '^[a-z-]+\.svg$' | sort | sed -n '1,480s/\.svg$//p' | tr '\n' ' ' | sed 's/ $//')
    export ICONS

    status=0
    timeout 120 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
      ${rig}/bin/caelestia-shell >shell.log 2>&1 || status=$?
    kill "$weston" 2>/dev/null || true

    if [ "$status" -ne 0 ] || ! grep -q 'RESULT ok' shell.log || grep -q 'No file name specified' shell.log; then
      echo "The shell ended with status $status; the end of its log:" >&2
      tail -n 60 shell.log >&2
      exit 1
    fi
    grep 'RESULT' shell.log | sed 's/^.*qml[^:]*: //'
    touch $out
  ''
