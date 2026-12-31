{ pkgs, window }:

# The install window's switch for a low-end machine ("Low-end PC", on the
# page that asks which machine this is): what it starts as, what a click
# on it does, and that the install is then asked for what it says (the
# answers' lowMemory, which fresh-install.sh writes in the machine's
# settings: tests/scripts/fresh-install-machine.bats has that half).
# And an install that stopped, started again with the same answers: the
# script deletes their file once it has read it, so each start needs it
# written anew.
#
#   nix build .#checks.x86_64-linux.install-window -L
#
# `window` is the window as the stick has it (installer/wizard). The test
# opens it with another command in place of `sudo fresh-install`
# (install-window/fresh-install), which describes a computer the test
# made up (install-window/describe.json, and the same with little memory
# and no config repo) and keeps the answers it's handed; what a hand
# would do with the mouse, the test does through the window's IPC
# (Wizard.qml). No desktop and no screen: the window opens in a
# compositor that draws nowhere.
pkgs.runCommand "install-window-test"
  { nativeBuildInputs = with pkgs; [ weston dbus coreutils gnugrep gnused jq ]; }
  ''
    # Qt wants a UTF-8 locale, and says so on every call otherwise.
    export LC_ALL=C.UTF-8
    install -m755 ${./install-window/fresh-install} fresh-install
    export SUCCUBI_INSTALLER_COMMAND=$PWD/fresh-install

    # A config repo with two machines, on a computer with 32 GB: `desk`,
    # which it's closest to, and `lap`, a low-end one.
    cp ${./install-window/describe.json} config.json
    # No config repo, on a computer with 4 GB.
    jq '.hosts = [] | .suggestedHost = "" | .newConfig = true | .ramMib = 3800 | .lowMemorySuggested = true' \
      config.json >small.json

    ipc() { ${window}/bin/succubi-installer ipc call installer "$@"; }
    # is WHAT WANTED CALL...: what the window answers the call with.
    is() {
      local what=$1 wanted=$2 got
      shift 2
      got=$(ipc "$@")
      if [ "$got" != "$wanted" ]; then
        echo "$round: $what is '$got', not '$wanted' (asked with: $*)" >&2
        return 1
      fi
    }
    until_is() {
      local wanted=$1
      shift
      local got
      for _ in $(seq 300); do
        got=$(ipc "$@" 2>ipc.log) || true
        [ "$got" = "$wanted" ] && return 0
        sleep 0.1
      done
      echo "$round: never got '$wanted' from: $* (the last answer: $got $(cat ipc.log))" >&2
      return 1
    }
    # The disk's and the account's passwords, and the summary's switch:
    # what's left to say before Install does anything.
    ready() {
      ipc set passphrase 'a passphrase' && ipc set passphraseAgain 'a passphrase' &&
        ipc set password secret && ipc set passwordAgain secret &&
        ipc page 6 && ipc toggle "Erase A disk (500G)" &&
        is "what's still missing" "" problem
    }
    # installed WANTED WHAT: the install ran, asked for WANTED where its
    # answers have WHAT (a jq filter).
    installed() {
      local got
      ipc install && until_is done phase || return 1
      got=$(jq -c "$2" "$ANSWERED")
      if [ "$got" != "$1" ]; then
        echo "$round: the install was asked for $got, not $1 (of its answers: $2)" >&2
        return 1
      fi
    }

    # round NAME DESCRIBED: the window, open on the computer DESCRIBED
    # says this is and past its welcome, then what the function `NAME`
    # does with it.
    round() {
      round=$1 dir=$PWD/$1
      mkdir "$dir"
      export HOME=$dir/home XDG_RUNTIME_DIR=$dir/run
      export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
      mkdir -p "$XDG_STATE_HOME/caelestia" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR/caelestia"
      chmod 700 "$XDG_RUNTIME_DIR"
      export DESCRIBED=$PWD/$2 ANSWERED=$dir/answers.json

      weston --backend=headless --socket=wl-test --idle-time=0 >"$dir/weston.log" 2>&1 &
      weston=$!
      for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl-test" ] && break; sleep 0.1; done
      # Drawn on the window's main thread. The window asks for a thread of
      # its own (shell.qml), and Qt's software renderer, which only the
      # tests use, crashes there now and then: it draws a Shape (the
      # spinner) whose item has just left the window.
      export WAYLAND_DISPLAY=wl-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software QSG_RENDER_LOOP=basic

      timeout 300 dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
        ${window}/bin/succubi-installer >"$dir/window.log" 2>&1 &
      window=$!

      status=0
      { until_is welcome phase && ipc start && until_is questions phase && "$round"; } || status=1

      kill "$window" 2>/dev/null || true
      wait "$window" 2>/dev/null || true
      kill "$weston" 2>/dev/null || true

      # None of the window's own lines failed on the way.
      if grep -E 'installer/[A-Za-z]+\.qml.*(Error|of undefined|of null)' "$dir/window.log" >"$dir/failed.log"; then
        echo "$round: lines of the install window failed:" >&2
        sed 's/^[^@]*//' "$dir/failed.log" | sort | uniq -c >&2
        status=1
      fi
      if [ "$status" -ne 0 ]; then
        echo "$round: failed. The window's log:" >&2
        cat "$dir/window.log" >&2
        return 1
      fi
      echo "$round: ok"
    }

    # A first machine with little memory starts as a low-end one, and the
    # switch says why.
    little_memory() {
      is "a new machine" true get newMachine &&
        is "low-end" true get lowEnd &&
        is "the switch" '{"checked":true,"tag":"suggested: 4 GB of memory","visible":true,"disabled":false}' row "Low-end PC" &&
        ipc set newName box && ipc set username ana && ipc set fullName Ana &&
        ready &&
        is "the summary saying so" true says "box, a new desktop, with the low-end settings" &&
        installed '[true,{"name":"box"}]' '[.lowMemory, .newHost]'
    }

    # A machine of the config starts as its own settings say, a new one
    # by this computer's memory, and a click changes either.
    by_the_machine() {
      is "the machine" desk get host &&
        is "desk's low-end" false get lowEnd &&
        is "the switch" '{"checked":false,"tag":"","visible":true,"disabled":false}' row "Low-end PC" &&
        ipc host lap && is "lap's low-end" true get lowEnd &&
        is "the switch on lap" '{"checked":true,"tag":"","visible":true,"disabled":false}' row "Low-end PC" &&
        ipc toggle "It's a new machine" && is "a new machine" true get newMachine &&
        is "low-end for a new machine set up like lap, with 32 GB" false get lowEnd &&
        ipc toggle "It's a new machine" && is "lap's low-end again" true get lowEnd &&
        ipc host desk && is "desk's low-end again" false get lowEnd &&
        ipc toggle "Low-end PC" && is "low-end after a click" true get lowEnd &&
        is "the switch after a click" '{"checked":true,"tag":"","visible":true,"disabled":false}' row "Low-end PC" &&
        ipc toggle "Low-end PC" && is "low-end after another" false get lowEnd &&
        ipc toggle "Low-end PC" &&
        ready &&
        is "the summary saying so" true says "desk (desktop), with the low-end settings" &&
        installed '[true,"desk"]' '[.lowMemory, .host]'
    }

    # Switched off on a machine whose settings have it on, it's off.
    switched_off() {
      ipc host lap && is "lap's low-end" true get lowEnd &&
        ipc toggle "Low-end PC" && is "low-end after a click" false get lowEnd &&
        ipc set disk /dev/nvme0n1 &&
        ready &&
        is "the summary not saying so" false says "with the low-end settings" &&
        is "the summary" true says "lap (laptop)" &&
        installed '[false,"lap"]' '[.lowMemory, .host]'
    }

    # Stopped, and started again: from the answers, which are the same
    # ones, and twice with "Try again".
    again() {
      stopped() { until_is failed phase && is "why it stopped" "Stopped on purpose." error; }
      ready && ipc install && stopped &&
        ipc set phase questions && ipc page 6 && ipc toggle "Erase A disk (500G)" && ipc install && stopped &&
        [ "$(jq -r .host "$ANSWERED")" = desk ] &&
        ipc tryAgain && stopped &&
        ipc tryAgain && until_is done phase &&
        [ "$(tr '\n' ',' <"$ANSWERED.runs")" = "install,install,install again,install again," ]
    }

    failed=0
    round little_memory small.json || failed=1
    round by_the_machine config.json || failed=1
    round switched_off config.json || failed=1
    STOPS=3 round again config.json || failed=1
    [ "$failed" -eq 0 ]
    touch $out
  ''
