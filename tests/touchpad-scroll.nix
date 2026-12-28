{ pkgs, shell }:

# Two-finger scrolling in the shell's lists, as home/caelestia.nix leaves
# it (home/caelestia-touchpad/touchpadscroll.cpp says what for): four times
# what the compositor says, slow fingers included, a glide when they leave,
# a stop at both ends; and a mouse wheel, and whatever goes by an event's
# angle, as they were.
#
#   nix build .#checks.x86_64-linux.touchpad-scroll -L
#
# `shell` is the caelestia shell as a machine has it, patches and all. The
# test runs it with one file changed, the one it starts
# (touchpad-scroll/shell.qml), and a module that makes the events
# (touchpad-scroll/fingers.cpp). No desktop and no screen: the window opens
# in a compositor that draws nowhere.
let
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./touchpad-scroll/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });

  inherit (pkgs.qt6) qtbase qtdeclarative;
  fingers = pkgs.runCommandCC "qml-fingers"
    { nativeBuildInputs = [ pkgs.pkg-config ]; buildInputs = [ qtbase qtdeclarative ]; dontWrapQtApps = true; }
    ''
      ${qtbase}/libexec/moc $(pkg-config --cflags Qt6Quick Qt6Qml Qt6Gui) ${./touchpad-scroll/fingers.cpp} -o fingers.moc
      mkdir -p $out/Fingers
      $CXX -std=c++20 -fPIC -shared -I. ${./touchpad-scroll/fingers.cpp} -o $out/Fingers/libfingers.so \
        -I${qtbase}/include/QtGui/${qtbase.version} -I${qtbase}/include/QtGui/${qtbase.version}/QtGui \
        -I${qtbase}/include/QtCore/${qtbase.version} -I${qtbase}/include/QtCore/${qtbase.version}/QtCore \
        $(pkg-config --cflags --libs Qt6Quick Qt6Qml Qt6Gui)
      printf 'module Fingers\nplugin fingers\n' >$out/Fingers/qmldir
    '';
in
pkgs.runCommand "touchpad-scroll-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused bash ]; }
  ''
    # run NAME LIST SCALE: the fingers on that list, in a home of its own;
    # SCALE is the animation scale of the shell's settings, 0 on a low-end
    # machine.
    run() {
      local status=0 weston
      export HOME=$PWD/$1/home XDG_RUNTIME_DIR=$PWD/$1/run
      export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache
      mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME/caelestia" "$XDG_CACHE_HOME" "$XDG_RUNTIME_DIR/caelestia"
      chmod 700 "$XDG_RUNTIME_DIR"
      printf '{"appearance":{"anim":{"durations":{"scale":%s}}}}\n' "$3" >"$XDG_CONFIG_HOME/caelestia/shell.json"
      weston --backend=headless --socket=wl-test --idle-time=0 >"$1/weston.log" 2>&1 &
      weston=$!
      for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done

      LIST=$2 QML2_IMPORT_PATH=${fingers} WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software LC_ALL=C.UTF-8 \
        timeout 120 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
        ${rig}/bin/caelestia-shell >"$1/shell.log" 2>&1 || status=$?
      kill "$weston" 2>/dev/null || true
      echo "$status" >"$1/status"
    }
    run flickable Flickable 1 &
    run list ListView 1 &
    run low-end ListView 0 &
    wait

    failed=0
    for list in flickable list low-end; do
      echo "== $list"
      grep -E 'CHECK|RESULT' $list/shell.log | sed 's/^.*qml[^:]*: //' || true
      if [ "$(cat $list/status)" -ne 0 ] || ! grep -q 'RESULT ok' $list/shell.log; then
        grep -q RESULT $list/shell.log || cat $list/shell.log >&2
        failed=1
      fi
    done
    [ "$failed" -eq 0 ]
    touch $out
  ''
