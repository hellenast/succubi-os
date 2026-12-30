{ pkgs, shell, lowEndShell }:

# The utilities panel (the one in the bottom right corner), as
# home/caelestia.nix leaves it:
#
# - Its toggle for the mouse's acceleration (home/caelestia-pointer):
#   that it's there, to the left of game mode's, on when the pointer is
#   "flat", and that a click asks `succubi-pointer` for the other one. And
#   on a low-end machine, which has no toggle for game mode, that the
#   mouse's is still there.
# - Its list of recordings: that a recording's play button opens it with
#   what the system plays videos with (xdg-open; the shell's own choice,
#   mpv, isn't installed, and the button did nothing), and its folder
#   button with the file manager.
#
#   nix build .#checks.x86_64-linux.utilities-panel -L
#
# `shell` is the caelestia shell as a machine has it, patches and all, and
# `lowEndShell` as a low-end machine has it. The test runs each with one
# file changed, the one it starts (utilities-panel/shell.qml): the panel's
# two cards in a window, and the clicks a hand would make.
# `succubi-pointer` is a stand-in (utilities-panel/succubi-pointer; the
# real command's own tests are tests/scripts, and the VM test has
# Hyprland take what it sets), and so is every program a button could
# start. No desktop and no screen: the window opens in a compositor that
# draws nowhere.
let
  rigOf = shell: shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./utilities-panel/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });
  rig = rigOf shell;
  lowEndRig = rigOf lowEndShell;
in
pkgs.runCommand "utilities-panel-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused bash ]; }
  ''
    mkdir bin
    install -m755 ${./utilities-panel/succubi-pointer} bin/succubi-pointer
    # What a recording's buttons could start: each writes its name and
    # what it was given to $STARTED. mpv is the shell's own choice of
    # player, which must not be the one.
    for program in xdg-open mpv vlc thunar; do
      printf '#!%s\necho "%s $*" >>"$STARTED"\n' "$(command -v bash)" "$program" >bin/$program
      chmod +x bin/$program
    done
    patchShebangs bin
    export PATH=$PWD/bin:$PATH LC_ALL=C.UTF-8

    # run NAME RIG GAME: the steps in RIG's shell, in a home of its own;
    # GAME is 1 where the shell has game mode's toggle.
    run() {
      local name=$1 rig=$2 status=0 weston
      export HOME=$PWD/$name/home XDG_RUNTIME_DIR=$PWD/$name/run STATE=$PWD/$name/pointer EXPECT_GAME_MODE=$3
      export STARTED=$PWD/$name/started CAELESTIA_RECORDINGS_DIR=$PWD/$name/recordings
      export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
      mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME/caelestia" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR/caelestia" "$STATE"
      chmod 700 "$XDG_RUNTIME_DIR"
      printf '{"paths":{"recordingsDir":"%s"}}\n' "$CAELESTIA_RECORDINGS_DIR" >"$XDG_CONFIG_HOME/caelestia/config.json"
      echo flat >"$STATE/profile"
      mkdir -p "$CAELESTIA_RECORDINGS_DIR"
      : >"$CAELESTIA_RECORDINGS_DIR/recording_20260101_12-00-00.mp4"

      weston --backend=headless --socket=wl-test --idle-time=0 >"$name/weston.log" 2>&1 &
      weston=$!
      for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done

      WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software \
        timeout 300 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
        "$rig/bin/caelestia-shell" >"$name/shell.log" 2>&1 || status=$?
      kill "$weston" 2>/dev/null || true
      wait "$weston" 2>/dev/null || true

      echo "== $name"
      grep -E 'STEP|CHECK|RESULT' "$name/shell.log" | sed 's/^.*qml[^:]*: //'
      if [ "$status" -ne 0 ] || ! grep -q 'RESULT ok' "$name/shell.log"; then
        echo "The shell ended with status $status, or the panel wasn't as it should be. Its log:" >&2
        cat "$name/shell.log" >&2
        exit 1
      fi

      # None of the panel's own lines failed on the way.
      if grep -E '(Toggles|SuccubiPointer|RecordingList)\.qml.*(Error|of undefined|of null)' "$name/shell.log" >"$name/failed.log"; then
        echo "Lines of the panel failed:" >&2
        sed 's/^[^@]*//' "$name/failed.log" | sort | uniq -c >&2
        exit 1
      fi

      # Each click asked for the other one, starting from flat; the third
      # was refused, and nothing was asked after it.
      if [ "$(cat "$STATE/asked")" != "adaptive
    flat
    adaptive" ]; then
        echo "The changes asked for weren't the three expected, but:" >&2
        cat "$STATE/asked" >&2
        exit 1
      fi
      [ "$(cat "$STATE/profile")" = flat ]

      # The recording was opened with what plays videos here, and shown
      # in the file manager: each started once, with the recording.
      for _ in $(seq 50); do [ "$(wc -l <"$STARTED" 2>/dev/null || echo 0)" -ge 2 ] && break; sleep 0.1; done
      if [ "$(sort "$STARTED")" != "thunar $CAELESTIA_RECORDINGS_DIR/recording_20260101_12-00-00.mp4
    xdg-open $CAELESTIA_RECORDINGS_DIR/recording_20260101_12-00-00.mp4" ]; then
        echo "What the recording's two buttons started wasn't the player and the file manager, but:" >&2
        cat "$STARTED" >&2 || echo "(nothing)" >&2
        exit 1
      fi
    }

    run desktop ${rig} 1
    run low-end ${lowEndRig} 0
    touch $out
  ''
