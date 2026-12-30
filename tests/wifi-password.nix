{ pkgs, shell }:

# The window that asks for a Wi-Fi password, as home/caelestia.nix leaves
# it, with a network that takes 8 seconds to connect to: it waits for that,
# and says that it failed only once it has. The shell's own said so at
# once for a network that wasn't saved yet, blamed the password, and gave
# up on one that took more than 4 seconds, which it then deleted.
#
#   nix build .#checks.x86_64-linux.wifi-password -L
#
# `shell` is the caelestia shell as a machine has it, patches and all. The
# test runs it with the file it starts changed (wifi-password/shell.qml),
# and with a stand-in for nmcli (wifi-password/nmcli), by its path: the
# shell brings the real one, ahead of what's in PATH. No desktop and no screen: the window opens in a
# compositor that draws nowhere.
let
  nmcli = pkgs.runCommand "nmcli-stand-in" { } ''
    install -m755 ${./wifi-password/nmcli} $out
    patchShebangs $out
  '';
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./wifi-password/shell.qml} $out/share/caelestia-shell/shell.qml
      substituteInPlace $out/share/caelestia-shell/services/Nmcli.qml --replace-fail '"nmcli"' '"${nmcli}"'
    '';
  });
in
pkgs.runCommand "wifi-password-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused bash ]; }
  ''
    mkdir state run
    export LC_ALL=C.UTF-8 STATE=$PWD/state SLOW=8
    export HOME=$PWD/home XDG_RUNTIME_DIR=$PWD/run
    export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
    mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR/caelestia"
    chmod 700 "$XDG_RUNTIME_DIR"

    weston --backend=headless --socket=wl-test --idle-time=0 >weston.log 2>&1 &
    weston=$!
    for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done
    status=0
    WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software \
      timeout 200 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
      ${rig}/bin/caelestia-shell >shell.log 2>&1 || status=$?
    kill "$weston" 2>/dev/null || true

    grep -E 'STEP|CHECK|RESULT' shell.log | sed 's/^.*qml[^:]*: //'
    echo "asked of nmcli: $(cat state/asked 2>/dev/null | tr "\n" " ")"
    if [ "$status" -ne 0 ] || ! grep -q 'RESULT ok' shell.log; then
      echo "The shell ended with status $status, or the window wasn't as it should be. Its log:" >&2
      cat shell.log >&2
      echo "What it ran nmcli with:" >&2
      cat state/calls >&2
      exit 1
    fi
    # The one with the right password is still there.
    [ "$(cat state/saved)" = right ] && [ -s state/up ]
    touch $out
  ''
