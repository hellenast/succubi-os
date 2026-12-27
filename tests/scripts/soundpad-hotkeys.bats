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
    [[ $output == *"usage: pwsp-hotkeys binds | play CHORD"* ]]
    run "$hotkeys" stop
    [ "$status" -eq 64 ]
}
