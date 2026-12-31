#!/usr/bin/env bats
# `drive-sync` (modules/system/drive-sync.nix): the wallpapers that come
# down from Proton Drive, and what was changed on this machine since,
# which stays.
#
# The stand-in for `proton-drive` has a folder for the Drive, $T/drive. It
# lists it as Proton's client does (without SHA-1s when $NO_SHA is set)
# and "downloads" by copying, except the file $BROKEN names.

load helpers

setup() {
    common_setup
    walls=$HOME/Pictures/Wallpapers
    drive=$T/drive/my-files/Wallpapers
    records=$XDG_STATE_HOME/drive-sync
    mkdir -p "$walls" "$drive"
    export DRIVE=$T/drive
    stub systemctl 'echo "systemctl $*" >>"$LOG/calls"'
    stub proton-drive '
[ -z "${OFFLINE-}" ] || exit 1
case "$1 $2" in
"filesystem list")
    [ "$4" != "${UNLISTED-}" ] || exit 1
    for f in "$DRIVE$4"/*; do
        [ -e "$f" ] || continue
        if [ -d "$f" ]; then
            jq -n --arg n "${f##*/}" "{type: \"folder\", name: {ok: true, value: \$n}}"
        else
            jq -n --arg n "${f##*/}" --arg s "$(sha1sum <"$f" | cut -d" " -f1)" --argjson z "$(stat -c %s "$f")" \
                --arg no "${NO_SHA-}" "{type: \"file\", name: {ok: true, value: \$n}, activeRevision:
                    {claimedSize: \$z, claimedDigests: (if \$no == \"\" then {sha1: \$s} else {} end)}}"
        fi
    done | jq -s .
    ;;
"filesystem download")
    [ "${5##*/}" != "${BROKEN-}" ] || exit 1
    echo "download ${5##*/}" >>"$LOG/calls"
    cp "$DRIVE$5" "$6/"
    ;;
*) exit 1 ;;
esac'
    sync=$(testable "$TOOL_DRIVE_SYNC")
}

plan() { "$sync" --check; }
nothing='{"added":[],"changed":[],"removed":[]}'

@test "drive-sync: brings what's new and changed, and deletes what's gone from the Drive" {
    echo one >"$drive/W1.jpg"
    echo two >"$drive/W2.jpg"
    echo mine >"$walls/mine.jpg"
    [ "$(plan)" = '{"added":["Wallpapers/W1.jpg","Wallpapers/W2.jpg"],"changed":[],"removed":[]}' ]
    run "$sync"
    [ "$status" -eq 0 ]
    [ "$output" = "Wallpapers: 2 new, 0 changed, 0 removed." ]
    [ "$(cat "$walls/W1.jpg")" = one ]
    grep -q "succubi-updates.service" "$LOG/calls"

    echo newer >"$drive/W1.jpg"
    rm "$drive/W2.jpg"
    [ "$(plan)" = '{"added":[],"changed":["Wallpapers/W1.jpg"],"removed":["Wallpapers/W2.jpg"]}' ]
    run "$sync"
    [ "$output" = "Wallpapers: 0 new, 1 changed, 1 removed." ]
    [ "$(cat "$walls/W1.jpg")" = newer ]
    [ ! -e "$walls/W2.jpg" ]
    # Copied in by hand: not the sync's.
    [ "$(cat "$walls/mine.jpg")" = mine ]
    # Nothing was changed here, so there's nothing to keep a copy of.
    [ ! -e "$records/replaced" ]

    run "$sync"
    [ "$output" = "Wallpapers: up to date." ]
}

# What happened on 2026-12-31: a new set put in the folder under the old
# names, and a deploy put the Drive's old ones back over it.
@test "drive-sync: wallpapers replaced, renamed and deleted here stay that way" {
    for n in 1 2 3; do echo "old $n" >"$drive/W$n.jpg"; done
    "$sync"
    rm "$walls/W1.jpg"
    echo "new 2" >"$walls/W2.jpg"
    mv "$walls/W3.jpg" "$walls/W4.jpg"
    : >"$LOG/calls"

    # Nothing for the bar to count.
    [ "$(plan)" = "$nothing" ]
    for _ in 1 2; do
        run "$sync"
        [ "$status" -eq 0 ]
        [ "$output" = "Wallpapers: left as on this machine, different on the Drive: W1.jpg (deleted here), W2.jpg (changed here), W3.jpg (deleted here)." ]
        [ "$(ls "$walls")" = $'W2.jpg\nW4.jpg' ]
        [ "$(cat "$walls/W2.jpg")" = "new 2" ]
    done
    [ ! -s "$LOG/calls" ]

    # Once the Drive has the same, they're synced files again.
    rm "$drive/W1.jpg" "$drive/W3.jpg"
    cp "$walls/W2.jpg" "$walls/W4.jpg" "$drive/"
    run "$sync"
    [ "$output" = "Wallpapers: up to date." ]
    echo "newer 2" >"$drive/W2.jpg"
    rm "$drive/W4.jpg"
    run "$sync"
    [ "$output" = "Wallpapers: 0 new, 1 changed, 1 removed." ]
    [ "$(cat "$walls/W2.jpg")" = "newer 2" ]
}

@test "drive-sync: changed both here and on the Drive, or deleted there, the one here stays" {
    echo old >"$drive/W1.jpg"
    echo old >"$drive/W2.jpg"
    "$sync"
    echo here >"$walls/W1.jpg"
    echo here >"$walls/W2.jpg"
    echo there >"$drive/W1.jpg"
    rm "$drive/W2.jpg"
    [ "$(plan)" = "$nothing" ]
    "$sync"
    "$sync"
    [ "$(cat "$walls/W1.jpg")" = here ]
    [ "$(cat "$walls/W2.jpg")" = here ]
}

@test "drive-sync: a file by hand under a name the Drive also has stays" {
    echo here >"$walls/W1.jpg"
    echo there >"$drive/W1.jpg"
    "$sync"
    run "$sync"
    [ "$output" = "Wallpapers: left as on this machine, different on the Drive: W1.jpg (changed here)." ]
    [ "$(cat "$walls/W1.jpg")" = here ]
}

@test "drive-sync: deleted here, it comes back when the Drive has a newer one" {
    echo old >"$drive/W1.jpg"
    "$sync"
    rm "$walls/W1.jpg"
    "$sync"
    echo newer >"$drive/W1.jpg"
    [ "$(plan)" = '{"added":["Wallpapers/W1.jpg"],"changed":[],"removed":[]}' ]
    "$sync"
    [ "$(cat "$walls/W1.jpg")" = newer ]
}

@test "drive-sync --from-drive: takes the Drive's, with a copy of what it replaces" {
    for n in 1 2 3; do echo "drive $n" >"$drive/W$n.jpg"; done
    "$sync"
    rm "$walls/W1.jpg" "$drive/W3.jpg"
    echo here >"$walls/W2.jpg"
    echo here >"$walls/W3.jpg"
    run "$sync" --from-drive
    [ "$output" = "Wallpapers: 1 new, 1 changed, 1 removed." ]
    [ "$(cat "$walls/W1.jpg" "$walls/W2.jpg")" = $'drive 1\ndrive 2' ]
    [ ! -e "$walls/W3.jpg" ]
    [ "$(cat "$records/replaced/Wallpapers/W2.jpg")" = here ]
    [ "$(cat "$records/replaced/Wallpapers/W3.jpg")" = here ]
    # A second copy doesn't replace the first.
    echo again >"$walls/W2.jpg"
    "$sync" --from-drive
    [ "$(cat "$records/replaced/Wallpapers/W2.jpg")" = here ]
    [ "$(cat "$records/replaced/Wallpapers/2-W2.jpg")" = again ]
}

# A machine synced by the version that only wrote down names: which side
# changed isn't known, so the Drive's comes and the one here is kept aside.
@test "drive-sync: the first sync after the old list of names loses nothing" {
    mkdir -p "$records"
    printf 'W1.jpg\nW2.jpg\nW3.jpg\n' >"$records/synced-Wallpapers.list"
    echo same | tee "$drive/W1.jpg" >"$walls/W1.jpg"
    echo there >"$drive/W2.jpg"
    echo here >"$walls/W2.jpg"
    echo gone >"$walls/W3.jpg"
    run "$sync"
    [ "$output" = "Wallpapers: 0 new, 1 changed, 1 removed." ]
    [ "$(cat "$walls/W2.jpg")" = there ]
    [ "$(cat "$records/replaced/Wallpapers/W2.jpg")" = here ]
    [ "$(cat "$records/replaced/Wallpapers/W3.jpg")" = gone ]
    [ ! -e "$records/replaced/Wallpapers/W1.jpg" ]
    [ ! -e "$records/synced-Wallpapers.list" ]
    echo mine >"$walls/W1.jpg"
    "$sync"
    [ "$(cat "$walls/W1.jpg")" = mine ]
}

@test "drive-sync: a download that fails leaves the file, and the next sync brings it" {
    echo old >"$drive/W1.jpg"
    "$sync"
    echo newer >"$drive/W1.jpg"
    echo two >"$drive/W2.jpg"
    BROKEN=W1.jpg run "$sync"
    [ "$status" -eq 0 ]
    [[ $output == *"couldn't download W1.jpg"* ]]
    [ "$(cat "$walls/W1.jpg" "$walls/W2.jpg")" = $'old\ntwo' ]
    BROKEN=W1.jpg run "$sync"
    "$sync"
    [ "$(cat "$walls/W1.jpg")" = newer ]
    # A new file that fails is still a new one.
    echo three >"$drive/W3.jpg"
    BROKEN=W3.jpg run "$sync"
    "$sync"
    [ "$(cat "$walls/W3.jpg")" = three ]
}

@test "drive-sync: with no SHA-1 on the Drive, the size tells" {
    export NO_SHA=1
    echo old >"$drive/W1.jpg"
    echo old >"$drive/W2.jpg"
    "$sync"
    run "$sync"
    [ "$output" = "Wallpapers: up to date." ]
    echo longer >"$drive/W1.jpg"
    echo "changed here" >"$walls/W2.jpg"
    "$sync"
    [ "$(cat "$walls/W1.jpg")" = longer ]
    [ "$(cat "$walls/W2.jpg")" = "changed here" ]
}

@test "drive-sync: offline, or a folder that can't be listed, changes nothing" {
    echo one >"$drive/W1.jpg"
    "$sync"
    before=$(cat "$records/state-Wallpapers.tsv")
    [ "$(OFFLINE=1 plan)" = '{"unavailable": true}' ]
    OFFLINE=1 run "$sync"
    [ "$status" -eq 0 ]
    [[ $output == *"nothing synced"* ]]
    UNLISTED=/my-files/Wallpapers run "$sync"
    [ "$status" -eq 0 ]
    [ "$output" = "Wallpapers: couldn't be listed; skipped." ]
    [ "$(cat "$walls/W1.jpg")" = one ]
    [ "$(cat "$records/state-Wallpapers.tsv")" = "$before" ]
}

@test "drive-sync: an option it doesn't know is an error, not a sync" {
    echo one >"$drive/W1.jpg"
    run "$sync" --chek
    [ "$status" -eq 2 ]
    [ ! -e "$walls/W1.jpg" ]
}
