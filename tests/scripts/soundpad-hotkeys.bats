#!/usr/bin/env bats
# `pwsp-hotkeys` (modules/desktop/soundpad.nix): the hotkeys set in the
# soundboard's window, for Hyprland to bind. `binds` lists the chords
# that have a sound, and `play CHORD` plays every slot on one.
#
# The hotkeys are a file the window writes, which each test makes with
# `slots`. The stand-in for `pwsp-cli` writes what it was asked to
# $LOG/pwsp-cli, one line an argument, with a line of dashes after each
# run.

load helpers

setup() {
    common_setup
    hotkeys=$(testable "$TOOL_SOUNDPAD")
    export XDG_CONFIG_HOME=$T/config
    mkdir -p "$XDG_CONFIG_HOME/pwsp"
    file=$XDG_CONFIG_HOME/pwsp/hotkeys.json
    stub pwsp-cli '
printf "%s\n" "$@" >>"$LOG/pwsp-cli"
echo ----- >>"$LOG/pwsp-cli"'
}

# slots NAME CHORD ...: the file with these slots; CHORD `-` is a slot
# with a sound and no key yet.
slots() {
    jq -n '
        $ARGS.positional as $given
        | [range(0; $given | length; 2) | {
            slot: $given[.],
            action: {name: "play", args: {file_path: "/sounds/\($given[.]).mp3"}},
            key_chord: (if $given[. + 1] == "-" then null else $given[. + 1] end)
        }] | {slots: .}' --args -- "$@" >"$file"
}

@test "binds: a chord is listed as Hyprland names its keys, with the chord as it was saved" {
    slots bonk Alt+A
    run "$hotkeys" binds
    [ "$status" -eq 0 ]
    [ "$output" = $'ALT + A\tAlt+A' ]
}

@test "binds: every modifier, digits and F keys" {
    slots one Ctrl+Alt+Shift+Super+F12 two Shift+1 three Ctrl+Z
    run "$hotkeys" binds
    [ "$status" -eq 0 ]
    [ "${#lines[@]}" -eq 3 ]
    [[ $output == *$'CTRL + ALT + SHIFT + SUPER + F12\tCtrl+Alt+Shift+Super+F12'* ]]
    [[ $output == *$'SHIFT + 1\tShift+1'* ]]
    [[ $output == *$'CTRL + Z\tCtrl+Z'* ]]
}

@test "binds: a slot with no key yet isn't listed" {
    slots bonk - horn Alt+B
    run "$hotkeys" binds
    [ "$status" -eq 0 ]
    [ "$output" = $'ALT + B\tAlt+B' ]
}

@test "binds: two slots on one chord are one bind" {
    slots bonk Alt+A horn Alt+A
    run "$hotkeys" binds
    [ "$status" -eq 0 ]
    [ "$output" = $'ALT + A\tAlt+A' ]
}

@test "binds: only chords of the shape the window records" {
    # A bare key, a key that isn't a letter, digit or F key, a lower-case
    # letter, a modifier alone, and text that would be a command.
    slots bare A escape Alt+Escape lower Alt+a alone Alt+ \
        command 'Alt+A"; touch '"$T"'/ran; echo "' spaced 'Alt + A' good Ctrl+B
    run "$hotkeys" binds
    [ "$status" -eq 0 ]
    [ "$output" = $'CTRL + B\tCtrl+B' ]
    [ ! -e "$T/ran" ]
}

@test "binds: nothing, and no failure, before any hotkey is set" {
    run "$hotkeys" binds
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "binds: nothing, and no failure, for a file caught half written" {
    printf '{"slots": [{"slot": "bonk", "key_ch' >"$file"
    run "$hotkeys" binds
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "binds: nothing, and no failure, for a file with no slots" {
    echo '{}' >"$file"
    run "$hotkeys" binds
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "play: the slot on that chord is played" {
    slots bonk Alt+A
    run "$hotkeys" play Alt+A
    [ "$status" -eq 0 ]
    [ "$(cat "$LOG/pwsp-cli")" = $'action\nplay-hotkey\n--\nbonk\n-----' ]
}

@test "play: every slot on that chord, and no other" {
    slots bonk Alt+A horn Alt+B clap Alt+A quiet -
    run "$hotkeys" play Alt+A
    [ "$status" -eq 0 ]
    [ "$(cat "$LOG/pwsp-cli")" = $'action\nplay-hotkey\n--\nbonk\n-----\naction\nplay-hotkey\n--\nclap\n-----' ]
}

@test "play: a slot's name is one argument, whatever is in it" {
    slots 'air horn (loud)' Alt+A '-v' Alt+A "it's; touch $T/ran" Alt+A
    run "$hotkeys" play Alt+A
    [ "$status" -eq 0 ]
    [ "$(cat "$LOG/pwsp-cli")" = "action
play-hotkey
--
air horn (loud)
-----
action
play-hotkey
--
-v
-----
action
play-hotkey
--
it's; touch $T/ran
-----" ]
    [ ! -e "$T/ran" ]
}

@test "play: a chord with no sound plays nothing" {
    slots bonk Alt+A
    run "$hotkeys" play Alt+B
    [ "$status" -eq 0 ]
    [ ! -e "$LOG/pwsp-cli" ]
}

@test "play: nothing, and no failure, with no hotkeys file" {
    run "$hotkeys" play Alt+A
    [ "$status" -eq 0 ]
    [ ! -e "$LOG/pwsp-cli" ]
}

@test "play: needs a chord" {
    slots bonk Alt+A
    run "$hotkeys" play
    [ "$status" -ne 0 ]
    [[ $output == *"play takes a chord"* ]]
    [ ! -e "$LOG/pwsp-cli" ]
}

@test "anything else is refused, with how it's used" {
    run "$hotkeys"
    [ "$status" -eq 64 ]
    [[ $output == *"usage: pwsp-hotkeys binds | play CHORD | watch"* ]]
    run "$hotkeys" stop
    [ "$status" -eq 64 ]
}

# --- watch: Hyprland makes the binds again after every save ---
#
# The stand-in for `systemctl` writes a line a run to $LOG/systemctl:
# what it was asked, a bar, and the chords the file had right then. A run
# takes $RUN_TAKES seconds, as the real one takes Hyprland a moment.

# start_watch: `pwsp-hotkeys watch` behind, in a process group of its
# own for teardown to stop, once it has made its first run.
start_watch() {
    stub systemctl '
printf "%s|%s\n" "$*" "$(jq -c "[.slots[]?.key_chord]" "$XDG_CONFIG_HOME/pwsp/hotkeys.json" 2>/dev/null)" >>"$LOG/systemctl"
sleep "${RUN_TAKES:-0}"'
    setsid "$hotkeys" watch 3>&- >"$LOG/watch" 2>&1 &
    watch=$!
    runs 1
    # A save before the watch is there isn't seen: inotifywait says when.
    local waited=0
    until grep -q 'Watches established' "$LOG/watch"; do
        sleep 0.05
        if ((++waited >= 200)); then
            echo "the watch never started:"
            cat "$LOG/watch"
            return 1
        fi
    done
}

# runs N [CHORDS]: waits until there have been N runs (and the last one
# read CHORDS, as JSON), ten seconds at most.
runs() {
    local waited=0
    until [ "$(wc -l <"$LOG/systemctl" 2>/dev/null || echo 0)" -ge "$1" ] &&
        { [ -z "${2-}" ] || [ "$(tail -n 1 "$LOG/systemctl")" = "--user start pwsp-hotkeys.service|$2" ]; }; do
        sleep 0.05
        if ((++waited >= 200)); then
            echo "the runs so far:"
            cat "$LOG/systemctl" || true
            return 1
        fi
    done
}

teardown() {
    [ -z "${watch-}" ] || kill -- "-$watch" 2>/dev/null || true
}

@test "watch: the binds are made once as it starts, then after a save" {
    start_watch
    [ "$(cat "$LOG/systemctl")" = "--user start pwsp-hotkeys.service|" ]

    slots bonk Alt+A
    runs 2 '["Alt+A"]'
}

@test "watch: a save made while the binds are being made is bound too" {
    # A sound, then its key, as the window's page saves them: the second
    # save landed while the first one's run was going, and was missed.
    export RUN_TAKES=1
    start_watch
    slots bonk -
    runs 2 '[null]'
    slots bonk Alt+A
    runs 3 '["Alt+A"]'
}

@test "watch: saves one right after the other make one run, of the last one" {
    start_watch
    slots bonk -
    runs 2 '[null]'
    # Made somewhere else, so that each is one write here.
    first=$(file=$T/draft && slots bonk Alt+A && cat "$file")
    second=$(file=$T/draft && slots bonk Alt+B && cat "$file")
    printf '%s' "$first" >"$file"
    printf '%s' "$second" >"$file"
    runs 3 '["Alt+B"]'
    sleep 1
    [ "$(wc -l <"$LOG/systemctl")" -eq 3 ]
}

@test "watch: the config folder is made when it isn't there yet" {
    rm -r "$XDG_CONFIG_HOME/pwsp"
    start_watch
    [ -d "$XDG_CONFIG_HOME/pwsp" ]
    slots bonk Ctrl+Shift+F9
    runs 2 '["Ctrl+Shift+F9"]'
}

@test "watch: a run that fails doesn't end the watch" {
    start_watch
    stub systemctl '
printf "%s|failed\n" "$*" >>"$LOG/systemctl"
exit 1'
    slots bonk -
    runs 2
    slots bonk Alt+A
    runs 3
    kill -0 "$watch"
}
