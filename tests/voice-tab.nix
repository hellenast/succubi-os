{ pkgs, shell }:

# The dashboard's AI tab (home/caelestia-voice): the limits it shows, the
# words while they're said, that each button asks for what it says, whose
# icon has the bars, and the history of both assistants.
#
#   nix build .#checks.x86_64-linux.voice-tab -L
#
# As tests/fun-page.nix does it: the shell as a machine has it, with the one
# file it starts changed (voice-tab/shell.qml), in a compositor that draws
# nowhere. `voice-assistant` is a stand-in (voice-tab/voice-assistant); the
# real one's tests are tests/voice-assistant.nix.
let
  rig = shell.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      cp ${./voice-tab/shell.qml} $out/share/caelestia-shell/shell.qml
    '';
  });
in
pkgs.runCommand "voice-tab-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused jq bash ]; }
  ''
    export HOME=$PWD/home XDG_RUNTIME_DIR=$PWD/run VOICE=$PWD/voice
    export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
    mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME/caelestia" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR/caelestia" "$VOICE" bin
    chmod 700 "$XDG_RUNTIME_DIR"
    echo '{}' >"$XDG_CONFIG_HOME/caelestia/shell.json"
    install -m755 ${./voice-tab/voice-assistant} bin/voice-assistant
    patchShebangs bin
    export PATH=$PWD/bin:$PATH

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
      echo "The shell ended with status $status, or the tab wasn't as it should be. Its log:" >&2
      cat shell.log >&2
      exit 1
    fi
    if grep -E 'Voice[A-Za-z]*\.qml.*(Error|of undefined|of null|Unable to assign|not defined|loop)' shell.log >failed.log; then
      echo "Lines of the AI tab failed:" >&2
      sort failed.log | uniq -c >&2
      exit 1
    fi
    wanted="claude --model sonnet
    --do mute
    --do unmute
    claude --text=Open ~/a file.txt
    claude --message
    --do pause
    --do pause
    --do edit
    --do send --text=Open the browser and play Chopin.
    --do deny --request r1
    --do allow --request r2
    claude --text=And lower the volume
    claude --message
    --do discard
    --do stop
    claude --again
    claude --open a
    gemini --message --new
    --do unmute-microphone"
    grep -v -x -e usage -e history -e list "$VOICE/asked" >asked
    diff <(echo "$wanted") asked || { echo "It asked for something else." >&2; exit 1; }
    touch $out
  ''
