#!/usr/bin/env bats
# `succubi-first-wallpaper` (modules/home/first-wallpaper.nix): the
# wallpaper a new install starts on, as a machine has it whose config repo
# names one of its own, theirs.jpg. SuccubiOS's own stands in until that
# file is there. And `succubi-sync` (modules/system/nix.nix), the config
# repo's file sync, which has it picked right after bringing it.
#
# The stand-in for `caelestia` writes what it was asked to $LOG/calls and,
# like the CLI, the wallpaper's path to its state folder (as $WRITES when
# set: the CLI may write the path another way than it was given it).

load helpers

setup() {
    common_setup
    walls=$HOME/Pictures/Wallpapers
    mkdir -p "$walls"
    chosen=$XDG_STATE_HOME/caelestia/wallpaper/path.txt
    mark=$XDG_STATE_HOME/succubios/wallpaper-stand-in
    # The name the machine's config gives, where home-manager writes it.
    mkdir -p "$HOME/.config/succubios"
    printf '%s' theirs.jpg >"$HOME/.config/succubios/default-wallpaper"
    stub caelestia '
echo "caelestia $*" >>"$LOG/calls"
[ "${CAELESTIA_RC:-0}" -eq 0 ] || exit "$CAELESTIA_RC"
if [ "$1 $2" = "wallpaper set" ]; then
    mkdir -p "$XDG_STATE_HOME/caelestia/wallpaper"
    printf "%s" "${WRITES:-$3}" >"$XDG_STATE_HOME/caelestia/wallpaper/path.txt"
fi'
}

calls() { cat "$LOG/calls" 2>/dev/null || true; }

# The OS's own wallpaper in the folder, as home-manager puts it there: a
# link to a file somewhere else.
own() {
    echo own >"$T/succubios-wallpaper.png"
    ln -s "$T/succubios-wallpaper.png" "$walls/succubios.png"
}

theirs() { echo theirs >"$walls/theirs.jpg"; }

# --- succubi-first-wallpaper ---------------------------------------------

@test "first wallpaper: a machine that names none of its own starts on the OS's, with nothing standing in" {
    pick=$(testable "$TOOL_WALLPAPER")
    own
    theirs
    printf '%s' succubios.png >"$HOME/.config/succubios/default-wallpaper"
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls)" = "caelestia wallpaper set $walls/succubios.png" ]
    [ ! -e "$mark" ]

    # And so with no name written at all, or an empty one.
    rm "$chosen" "$LOG/calls"
    : >"$HOME/.config/succubios/default-wallpaper"
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls)" = "caelestia wallpaper set $walls/succubios.png" ]
    rm "$chosen" "$LOG/calls" "$HOME/.config/succubios/default-wallpaper"
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls)" = "caelestia wallpaper set $walls/succubios.png" ]
    [ ! -e "$mark" ]
}

@test "first wallpaper: the name is read where XDG_CONFIG_HOME says, and may have a space in it" {
    pick=$(testable "$TOOL_WALLPAPER")
    own
    mkdir -p "$T/config/succubios"
    printf '%s\n' "my wall.png" >"$T/config/succubios/default-wallpaper"
    echo mine >"$walls/my wall.png"
    XDG_CONFIG_HOME=$T/config run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls)" = "caelestia wallpaper set $walls/my wall.png" ]
}

@test "first wallpaper: the one the machine names, when it's there" {
    pick=$(testable "$TOOL_WALLPAPER")
    own
    theirs
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls)" = "caelestia wallpaper set $walls/theirs.jpg" ]
    [ ! -e "$mark" ]
}

@test "first wallpaper: the OS's own stands in while the named one isn't there, and is marked as standing in" {
    pick=$(testable "$TOOL_WALLPAPER")
    own
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls)" = "caelestia wallpaper set $walls/succubios.png" ]
    [ -e "$mark" ]
}

@test "first wallpaper: with neither file, nothing is picked" {
    pick=$(testable "$TOOL_WALLPAPER")
    run "$pick"
    [ "$status" -eq 0 ]
    [ -z "$(calls)" ]
    [ ! -e "$mark" ]
}

@test "first wallpaper: standing in, the named one is picked once it's there, and nothing stands in any more" {
    pick=$(testable "$TOOL_WALLPAPER")
    own
    "$pick"
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls | wc -l)" -eq 1 ]
    [ -e "$mark" ]
    theirs
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls | tail -n 1)" = "caelestia wallpaper set $walls/theirs.jpg" ]
    [ "$(cat "$chosen")" = "$walls/theirs.jpg" ]
    [ ! -e "$mark" ]
    # And it's a choice like any other from then on.
    run "$pick"
    [ "$(calls | wc -l)" -eq 2 ]
}

@test "first wallpaper: standing in is known by the file, however the CLI wrote its path" {
    pick=$(testable "$TOOL_WALLPAPER")
    own
    WRITES=$T/succubios-wallpaper.png "$pick"
    [ "$(cat "$chosen")" = "$T/succubios-wallpaper.png" ]
    theirs
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls | tail -n 1)" = "caelestia wallpaper set $walls/theirs.jpg" ]
    [ ! -e "$mark" ]
}

@test "first wallpaper: another wallpaper chosen while it stood in stays, when the named one arrives" {
    pick=$(testable "$TOOL_WALLPAPER")
    own
    "$pick"
    echo other >"$walls/other.jpg"
    printf '%s' "$walls/other.jpg" >"$chosen"
    theirs
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls | wc -l)" -eq 1 ]
    [ "$(cat "$chosen")" = "$walls/other.jpg" ]
    [ ! -e "$mark" ]
    # Not even after going back to the OS's own by hand.
    printf '%s' "$walls/succubios.png" >"$chosen"
    run "$pick"
    [ "$(calls | wc -l)" -eq 1 ]
}

@test "first wallpaper: a wallpaper already chosen is left alone" {
    pick=$(testable "$TOOL_WALLPAPER")
    own
    theirs
    mkdir -p "${chosen%/*}"
    printf '%s' "$walls/succubios.png" >"$chosen"
    run "$pick"
    [ "$status" -eq 0 ]
    [ -z "$(calls)" ]
}

@test "first wallpaper: an empty record of the choice is no choice" {
    pick=$(testable "$TOOL_WALLPAPER")
    own
    mkdir -p "${chosen%/*}"
    : >"$chosen"
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls)" = "caelestia wallpaper set $walls/succubios.png" ]
    [ -e "$mark" ]
}

@test "first wallpaper: when the CLI fails, the next login tries again" {
    pick=$(testable "$TOOL_WALLPAPER")
    own
    CAELESTIA_RC=1 run "$pick"
    [ "$status" -ne 0 ]
    [ ! -s "$chosen" ]
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls | wc -l)" -eq 2 ]
    [ "$(cat "$chosen")" = "$walls/succubios.png" ]
    [ -e "$mark" ]
}

@test "first wallpaper: it's marked as standing in before the CLI is done with it" {
    pick=$(testable "$TOOL_WALLPAPER")
    own
    stub caelestia '[ -e "$XDG_STATE_HOME/succubios/wallpaper-stand-in" ] && echo marked >>"$LOG/calls"'
    run "$pick"
    [ "$status" -eq 0 ]
    [ "$(calls)" = marked ]
}

# --- succubi-sync ----------------------------------------------------------

# The config repo's own sync program, and the pick where the system has
# it: among the user's packages.
sync_setup() {
    sync=$(testable "$TOOL_SYNC")
    stub the-config-repos-sync 'echo "sync $*" >>"$LOG/calls"; exit "${SYNC_RC:-0}"'
    bin=$FAKE_RUN/current-system/etc/profiles/per-user/$(id -un)/bin
    mkdir -p "$bin"
    stub succubi-first-wallpaper 'echo "pick" >>"$LOG/calls"; exit "${PICK_RC:-0}"' "$bin"
}

@test "succubi-sync: runs the config repo's program with what it was given, and ends as it ended" {
    sync_setup
    run "$sync" --check
    [ "$status" -eq 0 ]
    [ "$(calls)" = "sync --check" ]
    SYNC_RC=3 run "$sync"
    [ "$status" -eq 3 ]
}

@test "succubi-sync: in a session, the first wallpaper is picked after a sync" {
    sync_setup
    HYPRLAND_INSTANCE_SIGNATURE=abc run "$sync"
    [ "$status" -eq 0 ]
    [ "$(calls)" = $'sync \npick' ]
}

@test "succubi-sync: not after --check, which brings nothing" {
    sync_setup
    HYPRLAND_INSTANCE_SIGNATURE=abc run "$sync" --check
    [ "$status" -eq 0 ]
    [ "$(calls)" = "sync --check" ]
}

@test "succubi-sync: not outside a session: the next login picks" {
    sync_setup
    HYPRLAND_INSTANCE_SIGNATURE='' run "$sync"
    [ "$status" -eq 0 ]
    [ "$(calls)" = "sync " ]
}

@test "succubi-sync: a sync that failed is still followed by the pick, and its status is what's returned" {
    sync_setup
    SYNC_RC=4 HYPRLAND_INSTANCE_SIGNATURE=abc run "$sync"
    [ "$status" -eq 4 ]
    [ "$(calls)" = $'sync \npick' ]
}

@test "succubi-sync: a pick that fails, or a machine without one, doesn't fail the sync" {
    sync_setup
    PICK_RC=1 HYPRLAND_INSTANCE_SIGNATURE=abc run "$sync"
    [ "$status" -eq 0 ]
    rm "$bin/succubi-first-wallpaper"
    HYPRLAND_INSTANCE_SIGNATURE=abc run "$sync"
    [ "$status" -eq 0 ]
}
