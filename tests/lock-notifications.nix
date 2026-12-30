{ pkgs, shell }:

# The lock screen's notifications: every notification of an app has a line
# of its own under the app's name, one below the other, with game mode on
# and off. With game mode on they were all drawn in the same place
# (home/caelestia.nix says why).
#
#   nix build .#checks.x86_64-linux.lock-notifications -L
#
# `shell` is the caelestia shell as a machine has it, patches and all. The
# test runs it with one file changed, the one it starts
# (lock-notifications/shell.qml): the lock screen's own notification list
# in a window, which then measures where each line ended up. No lock, no
# desktop and no screen: the window opens in a compositor that draws
# nowhere, and the notifications are sent on a bus of the test's own.
let
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./lock-notifications/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });

  # round NAME GAME_MODE HOW: the shell with game mode on or off, with
  # three notifications of one app that were already there when it started
  # (HOW saved: they come from the file the shell keeps them in) or that
  # arrive one after the other (HOW sent).
  round = pkgs.writeShellScript "lock-notifications-round" ''
    set -u
    name=$1 game_mode=$2 how=$3
    dir=$PWD/$name
    export HOME=$dir/home XDG_RUNTIME_DIR=$dir/run
    export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
    mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR/caelestia"
    chmod 700 "$XDG_RUNTIME_DIR"

    # Where the shell keeps what is on for now (game mode among it).
    printf '{ "gameMode": %s }\n' "$game_mode" >"$XDG_RUNTIME_DIR/caelestia/state.json"

    if [ "$how" = saved ]; then
      now=$(date +%s)
      ${pkgs.sqlite}/bin/sqlite3 "$XDG_STATE_HOME/caelestia/notifs.db" "
        PRAGMA user_version = 1;
        CREATE TABLE IF NOT EXISTS notifications (
          id TEXT PRIMARY KEY, time INTEGER NOT NULL, summary TEXT NOT NULL,
          body TEXT NOT NULL, app_icon TEXT NOT NULL,
          app_name TEXT NOT NULL, image TEXT NOT NULL,
          expire_timeout REAL NOT NULL, urgency INTEGER NOT NULL,
          resident INTEGER NOT NULL, has_action_icons INTEGER NOT NULL,
          actions TEXT NOT NULL, progress INTEGER NOT NULL
        );
        INSERT INTO notifications VALUES ('1', $(( (now - 180) * 1000 )), 'Alpha', 'the body of this one', char(), 'testapp', char(), -1, 1, 0, 0, '[]', -1);
        INSERT INTO notifications VALUES ('2', $(( (now - 120) * 1000 )), 'Bravo', 'the body of this one', char(), 'testapp', char(), -1, 1, 0, 0, '[]', -1);
        INSERT INTO notifications VALUES ('3', $(( (now - 60) * 1000 )), 'Charlie', 'the body of this one', char(), 'testapp', char(), -1, 1, 0, 0, '[]', -1);
      "
    fi

    weston --backend=headless --socket=wl-test --idle-time=0 >"$dir/weston.log" 2>&1 &
    weston=$!
    for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done
    export WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software

    send=true
    if [ "$how" = sent ]; then
      send='sleep 3; for name in Alpha Bravo Charlie; do notify-send -a testapp "$name" "the body of this one"; sleep 0.3; done'
    fi
    SETTLE_MS=9000 timeout 120 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
      sh -c "($send) & exec ${rig}/bin/caelestia-shell" >"$dir/shell.log" 2>&1
    status=$?
    kill "$weston" 2>/dev/null

    grep -E 'LINE|RESULT' "$dir/shell.log" | sed 's/^.*qml[^:]*: //'
    if [ "$status" -ne 0 ] || ! grep -q 'RESULT ok' "$dir/shell.log"; then
      echo "$name: the shell ended with status $status; its log:" >&2
      cat "$dir/shell.log" >&2
      exit 1
    fi
  '';
in
pkgs.runCommand "lock-notifications-test"
  { nativeBuildInputs = with pkgs; [ weston dbus libnotify jq coreutils gnugrep gnused ]; }
  ''
    for game_mode in true false; do
      for how in saved sent; do
        echo "--- game mode $game_mode, notifications $how"
        ${round} "game-mode-$game_mode-$how" "$game_mode" "$how"
      done
    done
    touch $out
  ''
