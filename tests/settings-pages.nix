{ pkgs, shell }:

# The settings window's two pages for what a machine is made of: "This
# computer", with its switch for a low-end PC and the question it asks
# right after ("Deploy now to apply it?"), and "Modules", with a switch
# for every module the machine can leave out (home/caelestia-settings).
# What each shows of what the command says, what a click asks the command
# for, what's said when the command refuses, and that Deploy deploys. And
# the "Updates" page's channel, stable or unstable, the same way.
#
#   nix build .#checks.x86_64-linux.settings-pages -L
#
# `shell` is the caelestia shell as a machine has it, patches and all. The
# test runs it with one file changed, the one it starts
# (settings-pages/shell.qml): the two pages in a window, and the steps a
# hand would take. `succubi-settings` and `deploy-from-bar` are stand-ins
# (settings-pages/succubi-settings keeps a made-up computer's settings in
# a folder; the real command's own tests are tests/scripts). No desktop
# and no screen: the window opens in a compositor that draws nowhere.
let
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./settings-pages/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });
in
pkgs.runCommand "settings-pages-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused jq bash ]; }
  ''
    export HOME=$PWD/home XDG_RUNTIME_DIR=$PWD/run
    export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
    mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR/caelestia" bin
    chmod 700 "$XDG_RUNTIME_DIR"

    # The two commands the pages run, found before any other.
    install -m755 ${./settings-pages/succubi-settings} bin/succubi-settings
    printf '#!%s\necho "$*" >>"$DEPLOYS"\n' "$(command -v bash)" >bin/deploy-from-bar
    chmod +x bin/deploy-from-bar
    # The recount a change of channel asks for.
    printf '#!%s\nexit 0\n' "$(command -v bash)" >bin/systemctl
    chmod +x bin/systemctl
    # A keyboard that's picked is the session's right away.
    printf '#!%s\necho "$*" >>"$HYPRCTL"\n' "$(command -v bash)" >bin/hyprctl
    chmod +x bin/hyprctl
    patchShebangs bin
    export PATH=$PWD/bin:$PATH STATE=$PWD/settings DEPLOYS=$PWD/deploys HYPRCTL=$PWD/hyprctl.log HYPRCTL_STUB=$PWD/bin/hyprctl

    weston --backend=headless --socket=wl-test --idle-time=0 >weston.log 2>&1 &
    weston=$!
    for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done
    export WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software LC_ALL=C.UTF-8

    status=0
    timeout 300 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
      ${rig}/bin/caelestia-shell >shell.log 2>&1 || status=$?
    kill "$weston" 2>/dev/null || true

    grep -E 'STEP|CHECK|RESULT' shell.log | sed 's/^.*qml[^:]*: //'
    if [ "$status" -ne 0 ] || ! grep -q 'RESULT ok' shell.log; then
      echo "The shell ended with status $status, or the pages weren't as they should be. Its log:" >&2
      cat shell.log >&2
      exit 1
    fi

    # None of the pages' own lines failed on the way.
    if grep -E '(ThisComputerPage|ModulesPage|UpdatesPage|DescribedSwitchRow|SuccubiSettings)\.qml.*(Error|of undefined|of null)' shell.log >failed.log; then
      echo "Lines of the settings pages failed:" >&2
      sed 's/^[^@]*//' failed.log | sort | uniq -c >&2
      exit 1
    fi

    # Deploy was asked for three times, by the Modules page's row, by the
    # low-end switch's question and by the Updates page after the channel
    # was changed, each for a rebuild of what's saved.
    if [ "$(cat "$DEPLOYS" 2>/dev/null)" != "--rebuild
    --rebuild
    --rebuild" ]; then
      echo "The deploys asked for weren't the three expected, but:" >&2
      cat "$DEPLOYS" >&2 || echo "(none)" >&2
      exit 1
    fi
    # The one keyboard that was saved reached the session, and the one
    # refused didn't.
    grep 'kb_' "$HYPRCTL" >keyboards || true
    if [ "$(cat keyboards)" != 'eval hl.config({ input = { kb_layout = "br", kb_variant = "", kb_model = "abnt2" } })' ]; then
      echo "The session's keyboard wasn't set as expected, but:" >&2
      cat keyboards >&2
      exit 1
    fi
    # The page has the install window's keyboards.
    list() { grep -oE '\{ name: "[^"]*", layout: "[^"]*", variant: "[^"]*", model: "[^"]*"' "$1"; }
    list ${../installer/wizard/installer/Setup.qml} >installer.list
    list ${../modules/home/caelestia-settings/ThisComputerPage.qml} >page.list
    diff installer.list page.list
    # And what was saved is what the switches were left at.
    [ "$(cat "$STATE/low")" = true ]
    [ "$(cat "$STATE/channel")" = unstable ]
    [ "$(jq -c . "$STATE/off")" = '["gaming/steam.nix","gaming/vr.nix","network/protonvpn.nix","system/secrets.nix"]' ]
    touch $out
  ''
