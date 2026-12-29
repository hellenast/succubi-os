{ pkgs, shell }:

# "Messages only from Beeper", the switch on the settings window's
# Notifications page (home/caelestia-beeper): with it on and Beeper
# running, what Vesktop, Discord, ZapZap and Signal send isn't kept or
# shown, and everything else is. With it off, as it starts, or with Beeper
# closed, theirs is there as always.
#
#   nix build .#checks.x86_64-linux.beeper-notifications -L
#
# `shell` is the caelestia shell as a machine has it, patches and all. The
# test runs it with one file changed, the one it starts
# (beeper-notifications/shell.qml), in a compositor that draws nowhere.
# Beeper is a stand-in: a program with a tray icon of the same name.
let
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./beeper-notifications/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });

  # A program with a tray icon, the tray menu's test's: GTK and the indicator library, found by
  # the wrapper the hook writes.
  tray = pkgs.stdenv.mkDerivation {
    name = "tray-with-a-menu";
    dontUnpack = true;
    nativeBuildInputs = [ pkgs.wrapGAppsHook3 pkgs.gobject-introspection ];
    buildInputs = [ pkgs.gtk3 pkgs.libayatana-appindicator (pkgs.python3.withPackages (p: [ p.pygobject3 ])) ];
    installPhase = ''
      install -Dm755 ${./tray-menu/tray.py} $out/bin/tray-with-a-menu
    '';
  };
in
pkgs.runCommand "beeper-notifications-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused libnotify ]; }
  ''
    export HOME=$PWD/home XDG_RUNTIME_DIR=$PWD/run
    export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
    mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR/caelestia"
    chmod 700 "$XDG_RUNTIME_DIR"

    weston --backend=headless --socket=wl-test --idle-time=0 >weston.log 2>&1 &
    weston=$!
    for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done
    export WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software GDK_BACKEND=wayland
    export BEEPER_ENDS=$PWD/beeper-ends

    status=0
    timeout 120 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- sh -c "
      ${tray}/bin/tray-with-a-menu Beeper_status_icon_1 $BEEPER_ENDS killed >beeper.log 2>&1 &
      exec ${rig}/bin/caelestia-shell" >shell.log 2>&1 || status=$?
    kill "$weston" 2>/dev/null || true

    grep -E 'CHECK|RESULT' shell.log | sed 's/^.*qml[^:]*: //'
    if [ "$status" -ne 0 ] || ! grep -q 'RESULT ok' shell.log; then
      echo "The shell ended with status $status; its log, and the stand-in's:" >&2
      cat shell.log beeper.log >&2
      exit 1
    fi
    touch $out
  ''
