{ pkgs, shell }:

# The settings window's "Fun" page (home/caelestia-fun): what every switch
# and drop-down shows with nothing picked, what each one saves, in the
# shell's own settings or through `succubi-effects`, that a refusal leaves
# the switch where it was, and that the list of wallpaper transitions has
# every one the shell has. And Wallpaper & style's switch for windows that
# lie over each other, which goes through `succubi-windows`.
#
#   nix build .#checks.x86_64-linux.fun-page -L
#
# As tests/settings-pages.nix does it: the shell as a machine has it, with
# the one file it starts changed (fun-page/shell.qml), in a compositor
# that draws nowhere. `succubi-effects` is a stand-in
# (fun-page/succubi-effects); the real one's tests are
# tests/scripts/succubi-effects.bats, and with the real Hyprland
# tests/desktop-boot.nix.
let
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./fun-page/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });
in
pkgs.runCommand "fun-page-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused jq bash ]; }
  ''
    export HOME=$PWD/home XDG_RUNTIME_DIR=$PWD/run
    export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
    mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME/caelestia" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR/caelestia" bin
    chmod 700 "$XDG_RUNTIME_DIR"
    echo '{}' >"$XDG_CONFIG_HOME/caelestia/shell.json"
    install -m755 ${./fun-page/succubi-effects} bin/succubi-effects
    install -m755 ${./fun-page/succubi-windows} bin/succubi-windows
    patchShebangs bin
    export PATH=$PWD/bin:$PATH EFFECTS=$PWD/effects

    weston --backend=headless --socket=wl-test --idle-time=0 >weston.log 2>&1 &
    weston=$!
    for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done
    export WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software LC_ALL=C.UTF-8

    status=0
    timeout 120 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
      ${rig}/bin/caelestia-shell >shell.log 2>&1 || status=$?
    kill "$weston" 2>/dev/null || true

    grep -E 'STEP|CHECK|RESULT' shell.log | sed 's/^.*qml[^:]*: //'
    if [ "$status" -ne 0 ] || ! grep -q 'RESULT ok' shell.log; then
      echo "The shell ended with status $status, or the page wasn't as it should be. Its log:" >&2
      cat shell.log >&2
      exit 1
    fi
    if grep -E '(FunPage|SuccubiWindows|WallpaperAndStyle|ChoiceRow|WallpaperTransitionPage|SuccubiEffects)\.qml.*(Error|of undefined|of null|Unable to assign|not defined)' shell.log >failed.log; then
      echo "Lines of the Fun page failed:" >&2
      sort failed.log | uniq -c >&2
      exit 1
    fi

    # The page's list of transitions is the shell's.
    sed -n '/^ENUM(WallpaperTransition,/,/^)/p' ${shell.src}/plugin/src/Caelestia/Config/enums.hpp \
      | grep -oE '^ +[A-Z][A-Za-z]+' | tr -d ' ' | sort >theirs
    [ "$(wc -l <theirs)" -gt 20 ] || { echo "The shell's transitions weren't found in enums.hpp" >&2; exit 1; }
    sed -n 's/^.*TRANSITIONS //p' shell.log | tr ' ' '\n' | sort >ours
    diff theirs ours || { echo "The transitions above aren't in both the shell (<) and the page (>)." >&2; exit 1; }

    # What was saved is what was picked.
    saved=$(jq -cS '[.background.desktopClock.enabled, .background.desktopClock.position, .background.desktopClock.scale, .background.desktopClock.background.enabled,
      .background.visualiser.enabled, .background.visualiser.autoHide, .background.wallpaperTransition,
      .appearance.deformScale, .utilities.toasts.nowPlaying, .lock.useWallpaper]' "$XDG_CONFIG_HOME/caelestia/shell.json")
    [ "$saved" = '[true,"top-left",1.5,true,true,false,"VoronoiShatter",4,true,true]' ] || { echo "shell.json has: $saved" >&2; exit 1; }
    [ "$(cat "$EFFECTS/glow" "$EFFECTS/border" "$EFFECTS/inactive" "$EFFECTS/wobble" | tr '\n' ' ')" = "around gradient see-through jelly " ]
    touch $out
  ''
