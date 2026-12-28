#!/usr/bin/env bats
# `succubi-pointer` (modules/home/pointer.nix): whether the pointer
# follows the mouse evenly ("flat") or speeds up with it ("adaptive"),
# saved in the user's state folder and handed to Hyprland, and which
# devices are touchpads, which stay adaptive.
#
# The stand-in for `hyprctl` writes what it was asked to $LOG/hyprctl and
# answers $HYPRCTL_SAYS (ok) with status $HYPRCTL_RC (0). The one for
# `udevadm` prints $T/udev, udev's list of devices as each test makes it.

load helpers
bats_require_minimum_version 1.5.0

setup() {
    common_setup
    pointer=$(testable "$TOOL_POINTER")
    saved=$XDG_STATE_HOME/succubios/pointer-accel
    export HYPRLAND_INSTANCE_SIGNATURE=test
    stub hyprctl '
printf "%s\n" "$*" >>"$LOG/hyprctl"
echo "${HYPRCTL_SAYS-ok}"
exit "${HYPRCTL_RC:-0}"'
    stub udevadm '
[ "$*" = "info --export-db" ] || exit 1
cat "$T/udev"'
}

told() { cat "$LOG/hyprctl" 2>/dev/null || true; }

# device NAME [PROPERTY...]: one more device in udev's list, with an
# input device's name and these properties.
device() {
    local name=$1
    shift
    {
        echo "P: /devices/made-up/input/input$RANDOM"
        echo "E: SUBSYSTEM=input"
        [ -z "$name" ] || echo "E: NAME=\"$name\""
        for property; do echo "E: $property"; done
        echo
    } >>"$T/udev"
}

@test "get: adaptive when nothing is saved, and when what's saved is neither" {
    run "$pointer" get
    [ "$status" -eq 0 ]
    [ "$output" = adaptive ]
    mkdir -p "${saved%/*}"
    echo sideways >"$saved"
    run "$pointer" get
    [ "$output" = adaptive ]
    : >"$saved"
    run "$pointer" get
    [ "$output" = adaptive ]
    [ -z "$(told)" ]
}

@test "get: flat when that's saved, with or without the end of its line" {
    mkdir -p "${saved%/*}"
    echo flat >"$saved"
    run "$pointer" get
    [ "$status" -eq 0 ]
    [ "$output" = flat ]
    printf flat >"$saved"
    run "$pointer" get
    [ "$output" = flat ]
}

@test "set: saves the choice and has Hyprland read it" {
    run --separate-stderr "$pointer" set flat
    [ "$status" -eq 0 ]
    [ "$output" = flat ]
    [ -z "$stderr" ]
    [ "$(cat "$saved")" = flat ]
    [ "$(told)" = 'eval succubios_pointer()' ]
    run "$pointer" get
    [ "$output" = flat ]

    run --separate-stderr "$pointer" set adaptive
    [ "$status" -eq 0 ]
    [ "$output" = adaptive ]
    [ "$(cat "$saved")" = adaptive ]
    [ "$(told | wc -l)" -eq 2 ]
    # Nothing is left of the writing.
    [ "$(ls "${saved%/*}")" = pointer-accel ]
}

@test "set: anything but the two is refused, and nothing is saved" {
    run "$pointer" set fast
    [ "$status" -eq 1 ]
    [ "$output" = 'succubi-pointer: the pointer is set to flat or adaptive, not "fast".' ]
    run "$pointer" set
    [ "$status" -eq 1 ]
    [ "$output" = 'succubi-pointer: the pointer is set to flat or adaptive, not "".' ]
    [ ! -e "$saved" ]
    [ -z "$(told)" ]
}

@test "toggle: the other one each time, starting from adaptive" {
    run --separate-stderr "$pointer" toggle
    [ "$status" -eq 0 ]
    [ "$output" = flat ]
    [ "$(cat "$saved")" = flat ]
    run --separate-stderr "$pointer" toggle
    [ "$status" -eq 0 ]
    [ "$output" = adaptive ]
    [ "$(cat "$saved")" = adaptive ]
    [ "$(told)" = 'eval succubios_pointer()
eval succubios_pointer()' ]
}

@test "set: with no Hyprland to tell, it's saved for the next login" {
    unset HYPRLAND_INSTANCE_SIGNATURE
    run --separate-stderr "$pointer" set flat
    [ "$status" -eq 0 ]
    [ "$output" = flat ]
    [ "$stderr" = "Saved. It applies at the next login: there's no Hyprland here to tell." ]
    [ "$(cat "$saved")" = flat ]
    [ -z "$(told)" ]
}

@test "set: a Hyprland that doesn't take it is said, and the choice is still saved" {
    HYPRCTL_SAYS='error: attempt to call a nil value' run --separate-stderr "$pointer" set flat
    [ "$status" -eq 1 ]
    [ "$output" = flat ]
    [ "$stderr" = "succubi-pointer: saved, but Hyprland didn't take it (error: attempt to call a nil value). It applies at the next login." ]
    [ "$(cat "$saved")" = flat ]

    # One that can't be reached at all, too.
    HYPRCTL_SAYS="couldn't connect" HYPRCTL_RC=1 run --separate-stderr "$pointer" set adaptive
    [ "$status" -eq 1 ]
    [ "$stderr" = "succubi-pointer: saved, but Hyprland didn't take it (couldn't connect). It applies at the next login." ]
    [ "$(cat "$saved")" = adaptive ]
}

@test "touchpads: the ones udev marks, as Hyprland names them" {
    device 'ASUF1203:00 2808:0217 Mouse' ID_INPUT=1 ID_INPUT_MOUSE=1
    device 'ASUF1203:00 2808:0217 Touchpad' ID_INPUT=1 ID_INPUT_TOUCHPAD=1 ID_INPUT_TOUCHPAD_INTEGRATION=internal
    device 'Logitech G502' ID_INPUT=1 ID_INPUT_MOUSE=1
    device 'SynPS/2 Synaptics TouchPad' ID_INPUT_TOUCHPAD=1
    run "$pointer" touchpads
    [ "$status" -eq 0 ]
    [ "$output" = 'asuf1203:00-2808:0217-touchpad
synps/2-synaptics-touchpad' ]
}

@test "touchpads: one is listed once, however many of udev's devices are its" {
    # The touchpad itself, and the event device under it, which has the
    # mark and no name.
    device 'ELAN0712:00 04F3:30FD Touchpad' ID_INPUT_TOUCHPAD=1
    device '' ID_INPUT_TOUCHPAD=1 DEVNAME=/dev/input/event7
    device 'ELAN0712:00 04F3:30FD Touchpad' ID_INPUT_TOUCHPAD=1
    run "$pointer" touchpads
    [ "$output" = 'elan0712:00-04f3:30fd-touchpad' ]
}

@test "touchpads: none on a machine without one, or where udev can't be asked" {
    device 'Logitech G502' ID_INPUT_MOUSE=1
    # Marked as not one.
    device 'Some Tablet' ID_INPUT_TOUCHPAD=0 ID_INPUT_TOUCHPAD=10
    run "$pointer" touchpads
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    stub udevadm 'exit 1'
    run "$pointer" touchpads
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "anything else is refused, with how it's used" {
    run "$pointer"
    [ "$status" -eq 64 ]
    [ "$output" = 'usage: succubi-pointer get | set flat|adaptive | toggle | touchpads' ]
    run "$pointer" flat
    [ "$status" -eq 64 ]
    [ ! -e "$saved" ]
}
