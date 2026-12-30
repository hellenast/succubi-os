#!/usr/bin/env bats
# `succubi-display` (modules/home/display): the screens' settings, tried,
# then kept or gone back from, and Hyprland told of each. What Hyprland
# does with them, its timer included, is tests/display-settings.nix's.
#
# `hyprctl` here writes what it was asked to $LOG and answers
# $HYPRCTL_SAYS (ok) with status $HYPRCTL_RC (0).

load helpers
bats_require_minimum_version 1.5.0

setup() {
    common_setup
    display=$(testable "$TOOL_DISPLAY")
    saved=$XDG_STATE_HOME/succubios/displays
    trying=$saved.trying
    export HYPRLAND_INSTANCE_SIGNATURE=test
    stub hyprctl '
printf "%s\n" "$*" >>"$LOG/hyprctl"
echo "${HYPRCTL_SAYS-ok}"
exit "${HYPRCTL_RC:-0}"'
    left="DP-2 2560x1440@165.00 0x0 1 0"
    right="HDMI-A-1 2560x1080@60.00 2560x-200 1.25 3"
}

told() { cat "$LOG/hyprctl" 2>/dev/null || true; }
save() {
    mkdir -p "${saved%/*}"
    printf '%s\n' "$@" >"$saved"
}

@test "display get: nothing with nothing saved, and only lines that make sense" {
    run "$display" get
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    save "$left" '"}) os.execute("x") 1x1@1 0x0 1 0' "DP-3 2560x1440@165 0x0 0 0" "DP-3 2560x1440@165 0x0 1 8" "DP-3 preferred 0x0 1 0" "$right"
    run "$display" get
    [ "$output" = "$left"$'\n'"$right" ]
}

@test "display screens: what Hyprland says of them" {
    HYPRCTL_SAYS="[]" run "$display" screens
    [ "$status" -eq 0 ]
    [ "$output" = "[]" ]
    [ "$(told)" = "monitors all -j" ]
    unset HYPRLAND_INSTANCE_SIGNATURE
    run "$display" screens
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-display: there's no Hyprland here to ask." ]
}

@test "display try: Hyprland is told, and nothing is saved" {
    save "$left"
    run --separate-stderr "$display" try "$left" "$right"
    [ "$status" -eq 0 ]
    [ -z "$output$stderr" ]
    [ "$(told)" = 'eval succubi_display.try()' ]
    run "$display" trying
    [ "$output" = "$left"$'\n'"$right" ]
    [ "$(cat "$saved")" = "$left" ]
}

@test "display try: what isn't a screen's settings is refused, all of it" {
    for wrong in "" "DP-2" "DP-2 2560x1440 0x0 1 0" "DP-2 2560x1440@165 0 1 0" "DP-2 2560x1440@165 0x0 0.0 0" "DP-2 2560x1440@165 0x0 1 9" "$left"$'\n'"$right"; do
        run "$display" try "$left" "$wrong"
        [ "$status" -eq 1 ]
        [[ $output == *"isn't a screen's settings"* ]]
    done
    run "$display" try
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-display: nothing to try." ]
    [ ! -e "$trying" ]
    [ -z "$(told)" ]
}

@test "display try: with no Hyprland, or one that refuses, nothing is being tried" {
    HYPRCTL_SAYS="no such thing" run "$display" try "$left"
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-display: Hyprland didn't take it (no such thing)." ]
    [ ! -e "$trying" ]
    HYPRCTL_RC=1 run "$display" try "$left"
    [ "$status" -eq 1 ]
    unset HYPRLAND_INSTANCE_SIGNATURE
    run "$display" try "$left"
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-display: there's no Hyprland here to try it with." ]
    [ ! -e "$trying" ]
}

@test "display keep: saved, and a screen that isn't there now keeps its own" {
    save "DP-2 1920x1080@60.00 0x0 1 0" "eDP-1 1920x1200@60.00 0x0 1.25 0"
    "$display" try "$left" "$right"
    run --separate-stderr "$display" keep
    [ "$status" -eq 0 ]
    [ -z "$output$stderr" ]
    [ "$(cat "$saved")" = "eDP-1 1920x1200@60.00 0x0 1.25 0"$'\n'"$left"$'\n'"$right" ]
    [ "$(told | tail -n 1)" = 'eval succubi_display.keep()' ]
    [ "$(ls "${saved%/*}")" = displays ]
}

@test "display keep: the first ones ever" {
    "$display" try "$left"
    "$display" keep
    [ "$(cat "$saved")" = "$left" ]
}

@test "display keep: once it went back it's too late" {
    save "$right"
    "$display" try "$left"
    "$display" revert
    [ "$(told | tail -n 1)" = reload ]
    run "$display" keep
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-display: too late: it's back to how it was." ]
    [ "$(cat "$saved")" = "$right" ]
}

@test "display keep: saved even when Hyprland then says no" {
    "$display" try "$left"
    HYPRCTL_SAYS=no run "$display" keep
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-display: saved, but Hyprland didn't take it (no)." ]
    [ "$(cat "$saved")" = "$left" ]
}

@test "display revert: what was kept stays, and nothing happens" {
    "$display" try "$left"
    "$display" keep
    before=$(told)
    run "$display" revert
    [ "$status" -eq 0 ]
    [ "$(told)" = "$before" ]
    [ "$(cat "$saved")" = "$left" ]
}

@test "display revert: Hyprland refusing says so" {
    "$display" try "$left"
    HYPRCTL_SAYS=no run "$display" revert
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-display: Hyprland didn't go back (no)." ]
}

@test "display load: what's saved, and a trial is over" {
    save "$right"
    "$display" try "$left"
    run "$display" load
    [ "$output" = "$right" ]
    [ ! -e "$trying" ]
}

@test "display reset: forgotten, now or at the next login" {
    save "$left"
    run --separate-stderr "$display" reset
    [ "$status" -eq 0 ]
    [ -z "$output$stderr" ]
    [ ! -e "$saved" ]
    [ "$(told)" = reload ]
    save "$left"
    HYPRCTL_SAYS=no run "$display" reset
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-display: forgotten, but Hyprland didn't take it (no). It applies at the next login." ]
    unset HYPRLAND_INSTANCE_SIGNATURE
    save "$left"
    run "$display" reset
    [ "$status" -eq 0 ]
    [ "$output" = "Forgotten. It applies at the next login: there's no Hyprland here to tell." ]
    [ ! -e "$saved" ]
}

@test "display: anything else says how it's used" {
    run "$display"
    [ "$status" -eq 64 ]
    [ "$output" = 'usage: succubi-display screens | get | try LINE... | keep | revert | reset' ]
}
