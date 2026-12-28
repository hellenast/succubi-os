{ pkgs, shell }:

# The launcher's list of results (Super, then typing), as
# home/caelestia.nix leaves it: whatever is typed and however fast, every
# line on show is the result for its place, and no line of an earlier
# search is left behind, drawn over another.
#
# That happened while animations had no length (game mode, a low-end
# machine): the list moves its lines with transitions, and one that takes
# no time left a line that was on its way out where it had been. The lists
# have no transitions then (the patch says more).
#
#   nix build .#checks.x86_64-linux.launcher-list -L
#
# `shell` is the caelestia shell as a machine has it, patches and all. The
# test runs it with one file changed, the one it starts
# (launcher-list/shell.qml): the list and a search field in a window, and
# keys typed at random, a few hundred searches in all. Three ways at
# once: with the animations as they are, held still as game mode holds
# them, and with the animation scale at 0 as a low-end machine's settings
# have it. The apps are made-up ones. No desktop and no screen: the window
# opens in a compositor that draws nowhere.
let
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./launcher-list/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });
in
pkgs.runCommand "launcher-list-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused bash ]; }
  ''
    # The apps the launcher finds: enough for more results than it shows
    # at once, with names that share letters.
    mkdir -p apps/applications
    number=0
    for name in VSCodium Sober Steam Spotify Spotube "OBS Studio" "PWSP (Soundpad)" "Beekeeper Studio" "Zen Browser" kitty \
        "Thunar File Manager" Vesktop Krita "VLC media player" Calculator Helium qBittorrent Drawing Loupe Settings; do
      number=$((number + 1))
      printf '[Desktop Entry]\nType=Application\nName=%s\nComment=An app for the test\nExec=true\nIcon=none\n' "$name" \
        >apps/applications/app$number.desktop
    done

    # run NAME SEED ROUNDS GAME SCALE: the typist in a home of its own;
    # GAME is 1 for game mode's hold on the animations, SCALE the
    # animation scale of the shell's settings.
    run() {
      local name=$1 status=0 weston
      export HOME=$PWD/$name/home XDG_RUNTIME_DIR=$PWD/$name/run
      export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache
      export XDG_DATA_HOME=$PWD/apps XDG_DATA_DIRS=$PWD/none
      mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME/caelestia" "$XDG_CACHE_HOME" "$XDG_RUNTIME_DIR/caelestia"
      chmod 700 "$XDG_RUNTIME_DIR"
      printf '{"appearance":{"anim":{"durations":{"scale":%s}}}}\n' "$5" >"$XDG_CONFIG_HOME/caelestia/shell.json"

      weston --backend=headless --socket=wl-test --idle-time=0 >"$name/weston.log" 2>&1 &
      weston=$!
      for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done

      SEED=$2 ROUNDS=$3 GAME=$4 WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software LC_ALL=C.UTF-8 \
        timeout 900 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
        ${rig}/bin/caelestia-shell >"$name/shell.log" 2>&1 || status=$?
      kill "$weston" 2>/dev/null || true
      wait "$weston" 2>/dev/null || true
      echo "$status" >"$name/status"
    }

    run moving 11 60 0 1 &
    run game-mode 12 100 1 1 &
    run low-end 13 100 0 0 &
    wait

    failed=0
    for name in moving game-mode low-end; do
      echo "== $name: $(grep -c 'CHECK round' $name/shell.log) rounds, $(grep 'RESULT' $name/shell.log | sed 's/^.*qml[^:]*: //')"
      wanted='RESULT ok (animations still)'
      [ $name != moving ] || wanted='RESULT ok (animations moving)'
      if [ "$(cat $name/status)" -ne 0 ] || ! grep -qF "$wanted" $name/shell.log; then
        echo "The shell ended with status $(cat $name/status), or lines of the list were out of place:" >&2
        grep 'CHECK round' $name/shell.log | grep -v ': fine$' | sed 's/^.*qml[^:]*: //' | head -n 20 >&2
        grep -q 'CHECK round' $name/shell.log || cat $name/shell.log >&2
        failed=1
      fi
      # None of the list's own lines failed on the way.
      if grep -E '(AppList|AppItem)\.qml.*(Error|of undefined|of null)' $name/shell.log >$name/failed.log; then
        echo "Lines of the launcher's list failed:" >&2
        sed 's/^[^@]*//' $name/failed.log | sort | uniq -c >&2
        failed=1
      fi
    done
    [ "$failed" -eq 0 ]
    touch $out
  ''
