#!/usr/bin/env bats
# `succubi-effects` (modules/home/effects.nix): the windows' effects
# picked on the settings window's Fun page, each saved in the user's state
# folder, and Hyprland told to read its config again.
#
# The stand-in for `hyprctl` writes what it was asked to $LOG/hyprctl and
# answers $HYPRCTL_SAYS (ok) with status $HYPRCTL_RC (0).

load helpers
bats_require_minimum_version 1.5.0

setup() {
    common_setup
    effects=$(testable "$TOOL_EFFECTS")
    saved=$XDG_STATE_HOME/succubios/effects
    export HYPRLAND_INSTANCE_SIGNATURE=test
    stub hyprctl '
printf "%s\n" "$*" >>"$LOG/hyprctl"
echo "${HYPRCTL_SAYS-ok}"
exit "${HYPRCTL_RC:-0}"'
}

told() { cat "$LOG/hyprctl" 2>/dev/null || true; }

@test "effects get: none of them with nothing saved" {
    run "$effects" get
    [ "$status" -eq 0 ]
    [ "$output" = 'glow off
border plain
inactive normal
wobble off
motion-blur off' ]
    [ -z "$(told)" ]
}

@test "effects get: what's saved, and the start for what makes no sense" {
    mkdir -p "$saved"
    printf inside >"$saved/glow"
    echo sideways >"$saved/border"
    echo 'normal dimmed' >"$saved/inactive"
    : >"$saved/motion-blur"
    run "$effects" get
    [ "$status" -eq 0 ]
    [ "$output" = 'glow inside
border plain
inactive normal
wobble off
motion-blur off' ]
}

@test "effects set: every value of every one is saved, and Hyprland reads its config again" {
    local pair count=0
    for pair in glow:inside glow:around glow:off border:gradient border:plain inactive:dimmed \
        inactive:see-through inactive:normal wobble:gentle wobble:jelly wobble:off motion-blur:on motion-blur:off; do
        run --separate-stderr "$effects" set "${pair%%:*}" "${pair#*:}"
        [ "$status" -eq 0 ]
        [ -z "$output$stderr" ]
        [ "$(cat "$saved/${pair%%:*}")" = "${pair#*:}" ]
        run "$effects" get
        [[ $'\n'$output$'\n' == *$'\n'"${pair%%:*} ${pair#*:}"$'\n'* ]]
        count=$((count + 1))
        [ "$(told | wc -l)" -eq "$count" ]
    done
    [ "$(told | sort -u)" = 'reload config-only' ]
    # Nothing is left of the writing.
    [ "$(ls "$saved" | tr '\n' ' ')" = 'border glow inactive motion-blur wobble ' ]
}

@test "effects set: what isn't one is refused, and nothing is saved" {
    run "$effects" set glow sideways
    [ "$status" -eq 1 ]
    [ "$output" = 'succubi-effects: glow can be: off inside around. Not "sideways".' ]
    run "$effects" set glow 'off inside'
    [ "$status" -eq 1 ]
    run "$effects" set glow
    [ "$status" -eq 1 ]
    [ "$output" = 'succubi-effects: glow can be: off inside around. Not "".' ]
    run "$effects" set sparkle on
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-effects: there's no effect called \"sparkle\": glow border inactive wobble motion-blur." ]
    run "$effects" set
    [ "$status" -eq 1 ]
    [ ! -e "$saved" ]
    [ -z "$(told)" ]
}

@test "effects set: with no Hyprland to tell, it's saved for the next login" {
    unset HYPRLAND_INSTANCE_SIGNATURE
    run --separate-stderr "$effects" set glow inside
    [ "$status" -eq 0 ]
    [ "$stderr" = "Saved. It applies at the next login: there's no Hyprland here to tell." ]
    [ "$(cat "$saved/glow")" = inside ]
    [ -z "$(told)" ]
}

@test "effects set: a Hyprland that doesn't take it is said, and the choice is still saved" {
    HYPRCTL_SAYS=no run --separate-stderr "$effects" set glow inside
    [ "$status" -eq 1 ]
    [ "$stderr" = "succubi-effects: saved, but Hyprland didn't take it (no). It applies at the next login." ]
    [ "$(cat "$saved/glow")" = inside ]
    HYPRCTL_RC=1 run --separate-stderr "$effects" set glow around
    [ "$status" -eq 1 ]
    [ "$(cat "$saved/glow")" = around ]
}

@test "effects: anything else is how it's used" {
    run "$effects"
    [ "$status" -eq 64 ]
    [ "$output" = 'usage: succubi-effects get | set NAME VALUE' ]
    run "$effects" toggle glow
    [ "$status" -eq 64 ]
}
