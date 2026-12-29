#!/usr/bin/env bats
# `succubi-windows` (modules/home/windows): tiles or windows that lie over
# each other, saved in the user's state folder, and Hyprland told to read
# its config again. What Hyprland then does is tests/windows-style.nix's.
#
# The stand-ins write what they were asked to $LOG; `hyprctl` answers
# $HYPRCTL_SAYS (ok) with status $HYPRCTL_RC (0).

load helpers
bats_require_minimum_version 1.5.0

setup() {
    common_setup
    windows=$(testable "$TOOL_WINDOWS")
    saved=$XDG_STATE_HOME/succubios/windows
    export HYPRLAND_INSTANCE_SIGNATURE=test
    stub hyprctl '
printf "%s\n" "$*" >>"$LOG/hyprctl"
echo "${HYPRCTL_SAYS-ok}"
exit "${HYPRCTL_RC:-0}"'
    stub dconf '
printf "%s\n" "$*" >>"$LOG/dconf"
exit "${DCONF_RC:-0}"'
}

told() { cat "$LOG/$1" 2>/dev/null || true; }

@test "windows get: tiles with nothing saved, and for what makes no sense" {
    run "$windows" get
    [ "$status" -eq 0 ]
    [ "$output" = tiles ]
    mkdir -p "${saved%/*}"
    echo sideways >"$saved"
    run "$windows" get
    [ "$output" = tiles ]
    printf floating >"$saved"
    run "$windows" get
    [ "$output" = floating ]
}

@test "windows set: saved, the apps' own buttons with it, and Hyprland reads its config again" {
    run --separate-stderr "$windows" set floating
    [ "$status" -eq 0 ]
    [ -z "$output$stderr" ]
    [ "$(cat "$saved")" = floating ]
    [ "$(told dconf)" = "write /org/gnome/desktop/wm/preferences/button-layout ':minimize,maximize,close'" ]
    run --separate-stderr "$windows" set tiles
    [ "$status" -eq 0 ]
    [ "$(cat "$saved")" = tiles ]
    [ "$(told dconf | tail -n 1)" = 'reset /org/gnome/desktop/wm/preferences/button-layout' ]
    [ "$(told hyprctl)" = $'reload config-only\nreload config-only' ]
}

@test "windows set: a setting GNOME's side won't take stops nothing" {
    DCONF_RC=1 run "$windows" set floating
    [ "$status" -eq 0 ]
    [ "$(cat "$saved")" = floating ]
}

@test "windows set: anything else is refused, and nothing changes" {
    run "$windows" set sideways
    [ "$status" -eq 1 ]
    [ "$output" = 'succubi-windows: windows can be: tiles floating. Not "sideways".' ]
    run "$windows" set
    [ "$status" -eq 1 ]
    [ ! -e "$saved" ]
    [ -z "$(told hyprctl)$(told dconf)" ]
}

@test "windows set: Hyprland refusing says so, and it stays saved" {
    HYPRCTL_SAYS=no run --separate-stderr "$windows" set floating
    [ "$status" -eq 1 ]
    [ "$stderr" = "succubi-windows: saved, but Hyprland didn't take it (no). It applies at the next login." ]
    [ "$(cat "$saved")" = floating ]
    HYPRCTL_RC=1 run "$windows" set floating
    [ "$status" -eq 1 ]
}

@test "windows set: with no Hyprland around it's for the next login" {
    unset HYPRLAND_INSTANCE_SIGNATURE
    run --separate-stderr "$windows" set floating
    [ "$status" -eq 0 ]
    [ "$stderr" = "Saved. It applies at the next login: there's no Hyprland here to tell." ]
    [ "$(cat "$saved")" = floating ]
    [ -z "$(told hyprctl)" ]
}

@test "windows: anything else says how it's used" {
    run "$windows"
    [ "$status" -eq 64 ]
    [ "$output" = 'usage: succubi-windows get | set tiles|floating' ]
}
