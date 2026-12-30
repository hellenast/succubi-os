{ pkgs, shell }:

# The settings window's "Display" page (home/caelestia-display): what it
# offers for a screen, how the screens are put next to each other when one
# is dragged or changes size, and applying it: kept, gone back from, by hand
# and by itself, and refused.
#
#   nix build .#checks.x86_64-linux.display-page -L
#
# As tests/fun-page.nix does it: the shell as a machine has it, with the one
# file it starts changed (display-page/shell.qml), in a compositor that
# draws nowhere. `succubi-display` is a stand-in; the real one's
# tests are tests/display-settings.nix and
# tests/scripts/succubi-display.bats.
let
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./display-page/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });
in
pkgs.runCommand "display-page-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused jq bash ]; }
  ''
    export HOME=$PWD/home XDG_RUNTIME_DIR=$PWD/run
    export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
    mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME/caelestia" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR/caelestia" bin screens
    chmod 700 "$XDG_RUNTIME_DIR"
    echo '{}' >"$XDG_CONFIG_HOME/caelestia/shell.json"
    install -m755 ${./display-page/succubi-display} bin/succubi-display
    patchShebangs bin
    export PATH=$PWD/bin:$PATH SCREENS=$PWD/screens
    install -m644 ${./display-page/screens.json} screens/now.json
    install -m644 ${./display-page/screens.json} screens/first.json

    weston --backend=headless --socket=wl-test --idle-time=0 >weston.log 2>&1 &
    weston=$!
    for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done
    export WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software LC_ALL=C.UTF-8

    status=0
    timeout 120 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
      ${rig}/bin/caelestia-shell >shell.log 2>&1 || status=$?
    kill "$weston" 2>/dev/null || true

    grep -E 'STEP|CHECK|RESULT' shell.log | sed 's/^.*qml[^:]*: //' || true
    if [ "$status" -ne 0 ] || ! grep -q 'RESULT ok' shell.log; then
      echo "The shell ended with status $status, or the page wasn't as it should be. Its log:" >&2
      cat shell.log screens/asked >&2
      exit 1
    fi
    if grep -E '(DisplayPage|ScreenMap|ChoiceRow|SuccubiDisplay)\.qml.*(Error|of undefined|of null|Unable to assign|not defined|loop)' shell.log >failed.log; then
      echo "Lines of the Display page failed:" >&2
      sort failed.log | uniq -c >&2
      exit 1
    fi

    # What was asked for, in this order.
    grep -vE '^(get|screens)$' screens/asked >asked
    diff - asked <<'END'
    try DP-2 1920x1080@60.00 1080x300 1.25 0 HDMI-A-1 2560x1080@60.00 0x0 1 3
    keep
    reset
    try DP-2 2560x1440@144.00 0x0 1 0 HDMI-A-1 2560x1080@60.00 2560x0 1 0
    revert
    try DP-2 2560x1440@119.99 0x0 1 0 HDMI-A-1 2560x1080@60.00 2560x0 1 3
    reset
    try DP-2 2560x1440@165.00 0x0 1 0 HDMI-A-1 1920x1080@50.00 2560x0 1 3
    END
    touch $out
  ''
