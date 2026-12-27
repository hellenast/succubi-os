{ pkgs, shell }:

# A tray icon's menu, while what it shows goes away: the program takes
# entries out of its menu, and then ends, with the menu open. The shell's
# menu read each entry's text, icon and state as if it were always there,
# and for the moment it wasn't, every such line failed: a screenful of
# "TypeError: Cannot read property ... of null" in the shell's log for
# each menu closed that way (home/caelestia.nix says what the lines read
# now).
#
#   nix build .#checks.x86_64-linux.tray-menu -L
#
# `shell` is the caelestia shell as a machine has it, patches and all. The
# test runs it with one file changed, the one it starts
# (tray-menu/shell.qml): the bar's popouts in a window, which opens the
# menu of the tray icon that tray-menu/tray.py puts up. No desktop and no
# screen: the window opens in a compositor that draws nowhere, and the
# icon is on a bus of the test's own, next to another that stays.
let
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./tray-menu/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });

  # The program with the icon: GTK and the indicator library, found by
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
pkgs.runCommand "tray-menu-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused ]; }
  ''
    # round HOW: the menu open, and then what it shows gone the way HOW
    # says (tray-menu/tray.py, and shell.qml for "quit").
    round() {
      how=$1 dir=$PWD/$1
      export HOME=$dir/home XDG_RUNTIME_DIR=$dir/run
      export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
      mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR/caelestia"
      chmod 700 "$XDG_RUNTIME_DIR"

      weston --backend=headless --socket=wl-test --idle-time=0 >"$dir/weston.log" 2>&1 &
      weston=$!
      for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done
      export WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software GDK_BACKEND=wayland
      export OPENED_MARK=$dir/menu-opened HOW=$how

      status=0
      timeout 120 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- sh -c "
        ${tray}/bin/tray-with-a-menu stays >$dir/stays.log 2>&1 &
        stays=\$!
        ${tray}/bin/tray-with-a-menu leaves $OPENED_MARK $how >$dir/leaves.log 2>&1 &
        ${rig}/bin/caelestia-shell
        status=\$?
        kill \$stays 2>/dev/null
        exit \$status" >"$dir/shell.log" 2>&1 || status=$?
      kill "$weston" 2>/dev/null || true

      grep -E 'MENU|PICKED|ICON|RESULT' "$dir/shell.log" | sed 's/^.*qml[^:]*: //'
      if [ "$status" -ne 0 ] || ! grep -q 'RESULT ok' "$dir/shell.log"; then
        echo "$how: the shell ended with status $status, or never got to see the menu open and its icon go. Its log, and the tray programs':" >&2
        cat "$dir/shell.log" "$dir/leaves.log" "$dir/stays.log" >&2
        exit 1
      fi

      # What the test is for: none of the menu's lines failed on the way.
      if grep -E 'modules/bar/popouts/(TrayMenu|Content)\.qml' "$dir/shell.log" >"$dir/failed.log"; then
        echo "$how: lines of the tray menu failed while what it showed went away:" >&2
        sed 's/^[^@]*//' "$dir/failed.log" | sort | uniq -c >&2
        return 1
      fi
    }

    failed=0
    for how in rebuilt quit killed; do
      echo "--- the menu open, and its program $how"
      mkdir "$how"
      round "$how" || failed=1
    done
    [ "$failed" -eq 0 ]
    touch $out
  ''
