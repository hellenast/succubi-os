#!/usr/bin/env bats
# `succubi-settings` (modules/system/settings.nix): who uses the machine,
# changed from a command instead of by editing user.json.
#
# ~/succubi-os is a made-up one: the shared user.json, and a folder for this
# machine in hosts/ (the command saves into hosts/<name>/user.json). What
# the running system was built with, which it compares against, is the
# file `deployed` writes; `deploy` is a stand-in that writes to
# $LOG/deploy. The time zones and languages are the real lists.

load helpers
bats_require_minimum_version 1.5.0

# Made for these tests; the second has no name after it.
KEY1='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOZv3u1FcPakdezBy2z08Cu3Sq8MEAlVFoc2my8soc4/ tester@laptop'
KEY2='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIM80exkodzMevCltjZxxwQl5EZ9zd9BZgeVp1tOVic9'

setup() {
    common_setup
    repo=$HOME/succubi-os
    host=$(cat /proc/sys/kernel/hostname)
    shared=$repo/user.json
    own=$repo/hosts/$host/user.json
    mkdir -p "$repo/hosts/$host"
    jq -n --arg key "$KEY1" '{
        username: "tester", userDescription: "Tester", timeZone: "Europe/Lisbon",
        defaultLocale: "en_US.UTF-8", sshAuthorizedKeys: [$key]
    }' >"$shared"
    cp "$shared" "$T/shared.before"
    stub deploy 'echo "deploy $*" >>"$LOG/deploy"'
    settings=$(testable "$TOOL_SETTINGS")
}

# deployed [FILTER]: the running system was built with the shared
# user.json, changed by the jq FILTER.
deployed() {
    mkdir -p "$FAKE_RUN/current-system/etc/succubios"
    jq "(. + { overridden: [] }) | ${1:-.}" "$shared" >"$FAKE_RUN/current-system/etc/succubios/user.json"
}

own() { jq -c "${1:-.}" "$own"; }
shared_untouched() { cmp -s "$shared" "$T/shared.before"; }

# --- show ---

@test "show: what's saved, the keys numbered and by their name" {
    run "$settings" show
    [ "$status" -eq 0 ]
    [ "$output" = "Name        Tester
Time zone   Europe/Lisbon
Language    en_US.UTF-8
SSH keys    1) tester@laptop
Username    tester" ]
}

@test "show: a key with no name by its start, a name with spaces whole" {
    jq --arg key "$KEY2" '.sshAuthorizedKeys = [$key, "ssh-ed25519 AAAAsame my old laptop"]' "$shared" >"$own"
    run "$settings" show
    [[ $output == *"SSH keys    1) ssh-ed25519 AAAAC3NzaC1lZDI1..., 2) my old laptop"* ]]
}

@test "show: no key says there's no SSH server" {
    echo '{ "sshAuthorizedKeys": [] }' >"$own"
    run "$settings" show
    [[ $output == *"SSH keys    none (no SSH server)"* ]]
}

@test "show: the machine's own values over the shared ones" {
    echo '{ "timeZone": "Asia/Tokyo" }' >"$own"
    run "$settings" show
    [[ $output == *"Name        Tester"* ]]
    [[ $output == *"Time zone   Asia/Tokyo"* ]]
}

@test "show: what the running system wasn't built with is listed as not deployed" {
    deployed
    echo '{ "timeZone": "Asia/Tokyo", "userDescription": "Someone" }' >"$own"
    run "$settings" show
    [ "${lines[-1]}" = 'Not deployed yet: Name, Time zone. Run `deploy` to apply.' ]
    # The line before it is empty.
    [[ $output == *"Username    tester"$'\n\n'"Not deployed yet"* ]]
}

@test "show: every setting can be the one not deployed" {
    deployed '.defaultLocale = "pt_BR.UTF-8" | .sshAuthorizedKeys = []'
    run "$settings" show
    [ "${lines[-1]}" = 'Not deployed yet: Language, SSH keys. Run `deploy` to apply.' ]
}

@test "show: nothing to deploy when the system was built with what's saved" {
    deployed
    run "$settings" show
    [[ $output != *"Not deployed"* ]]
    [ "${lines[-1]}" = "Username    tester" ]
}

@test "show: a system from before this command has nothing to compare with" {
    echo '{ "timeZone": "Asia/Tokyo" }' >"$own"
    run "$settings" show
    [ "$status" -eq 0 ]
    [[ $output != *"Not deployed"* ]]
}

@test "show: a setting the machine's variables.nix sets shows what the machine uses, and where" {
    deployed '.sshAuthorizedKeys = [] | .timeZone = "Asia/Tokyo" | .overridden = ["sshAuthorizedKeys", "timeZone"]'
    run "$settings" show
    [[ $output == *"Time zone   Asia/Tokyo  (set in hosts/$host/variables.nix)"* ]]
    [[ $output == *"SSH keys    none (no SSH server)  (set in hosts/$host/variables.nix)"* ]]
    [[ $output == *"Name        Tester"$'\n'* ]]
    # user.json says otherwise for both, and that's not something to deploy.
    [[ $output != *"Not deployed"* ]]
}

@test "show --json: the same, for the settings window" {
    deployed '.overridden = ["sshAuthorizedKeys"] | .sshAuthorizedKeys = []'
    echo '{ "timeZone": "Asia/Tokyo" }' >"$own"
    run "$settings" show --json
    [ "$status" -eq 0 ]
    [ "$(jq -r .host <<<"$output")" = "$host" ]
    [ "$(jq -r .saved.timeZone <<<"$output")" = Asia/Tokyo ]
    [ "$(jq -r .saved.username <<<"$output")" = tester ]
    [ "$(jq -r .applied.timeZone <<<"$output")" = Europe/Lisbon ]
    [ "$(jq -c '.applied | has("overridden")' <<<"$output")" = false ]
    [ "$(jq -c .overridden <<<"$output")" = '["sshAuthorizedKeys"]' ]
    [ "$(jq -c .pending <<<"$output")" = '["timeZone"]' ]
}

@test "show --json: before the first deploy with it: nothing applied, nothing pending" {
    echo '{ "timeZone": "Asia/Tokyo" }' >"$own"
    run "$settings" show --json
    [ "$(jq -c '[.applied, .overridden, .pending]' <<<"$output")" = '[null,[],[]]' ]
}

# --- Saving ---

@test "timezone: saved for this machine only, and nothing else in its file" {
    run "$settings" timezone America/Sao_Paulo
    [ "$status" -eq 0 ]
    [ "$output" = "Saved for this machine (~/succubi-os/hosts/$host/user.json). Run \`deploy\` to apply it." ]
    [ "$(own)" = '{"timeZone":"America/Sao_Paulo"}' ]
    [ "$(stat -c %a "$own")" = 644 ]
    shared_untouched
    # No temporary file left next to it.
    [ "$(ls -A "$repo/hosts/$host")" = user.json ]
}

@test "timezone: the machine's other settings stay" {
    echo '{ "userDescription": "Someone" }' >"$own"
    run "$settings" timezone America/Sao_Paulo
    [ "$(own)" = '{"userDescription":"Someone","timeZone":"America/Sao_Paulo"}' ]
}

@test "timezone: an older name for a zone is one too" {
    run "$settings" timezone Brazil/East
    [ "$status" -eq 0 ]
    [ "$(own .timeZone)" = '"Brazil/East"' ]
}

@test "timezone: already that: said, and nothing written" {
    run "$settings" timezone Europe/Lisbon
    [ "$status" -eq 0 ]
    [ "$output" = "The time zone is already Europe/Lisbon." ]
    [ ! -e "$own" ]
}

@test "timezone: not one: refused, with the ones close to it" {
    run "$settings" timezone Lisbon
    [ "$status" -eq 1 ]
    [ "${lines[0]}" = "Close to it: Europe/Lisbon" ]
    [ "${lines[1]}" = "succubi-settings: 'Lisbon' isn't a time zone (\`succubi-settings timezones\` lists them)." ]
    [ ! -e "$own" ]
}

@test "timezone: the city found with a space for its underscore, whatever the region" {
    run "$settings" timezone "Brasil/sao paulo"
    [ "$status" -eq 1 ]
    [ "${lines[0]}" = "Close to it: America/Sao_Paulo" ]
}

@test "timezone: at most 8 close ones, and none when nothing is" {
    run "$settings" timezone America
    [ "$status" -eq 1 ]
    [ "$(wc -w <<<"${lines[0]#Close to it: }")" -eq 8 ]
    run "$settings" timezone Nowhere/Atlantis
    [ "$status" -eq 1 ]
    [[ $output != *"Close to it"* ]]
    [ "${#lines[@]}" -eq 1 ]
}

@test "timezone: only a whole name counts" {
    run "$settings" timezone Europe/Lisbo
    [ "$status" -eq 1 ]
    run "$settings" timezone 'Europe/L.sbon'
    [ "$status" -eq 1 ]
}

@test "locale: the short form is completed" {
    run "$settings" locale pt_BR
    [ "$status" -eq 0 ]
    [ "$(own)" = '{"defaultLocale":"pt_BR.UTF-8"}' ]
}

@test "locale: the whole form, and already that" {
    run "$settings" locale pt_BR.UTF-8
    [ "$(own .defaultLocale)" = '"pt_BR.UTF-8"' ]
    run "$settings" locale pt_BR
    [ "$output" = "The language is already pt_BR.UTF-8." ]
}

@test "locale: not one: refused, with the ones close to it, as it was typed" {
    run "$settings" locale pt
    [ "$status" -eq 1 ]
    [ "${lines[0]}" = "Close to it: pt_BR.UTF-8 pt_PT.UTF-8" ]
    [ "${lines[1]}" = "succubi-settings: 'pt' isn't a language this system has (\`succubi-settings locales\` lists them)." ]
    run "$settings" locale pt_BR.ISO-8859-1
    [ "$status" -eq 1 ]
    [[ ${lines[0]} == "Close to it: pt_BR.UTF-8" ]]
    [ ! -e "$own" ]
}

@test "name: saved, spaces and accents included" {
    run "$settings" name "José da Conceição"
    [ "$status" -eq 0 ]
    [ "$(own)" = '{"userDescription":"José da Conceição"}' ]
    run "$settings" name "José da Conceição"
    [ "$output" = "The name is already José da Conceição." ]
}

@test "name: empty, too long, or with what /etc/passwd can't hold: refused" {
    run "$settings" name ""
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: the name can't be empty." ]
    run "$settings" name "$(printf 'x%.0s' {1..101})"
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: the name can't be longer than 100 characters." ]
    run "$settings" name "a:b"
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: the name can't have a colon or a line break in it." ]
    run "$settings" name "a"$'\n'"b"
    [ "$status" -eq 1 ]
    [ ! -e "$own" ]
}

@test "name: 100 characters is fine" {
    run "$settings" name "$(printf 'x%.0s' {1..100})"
    [ "$status" -eq 0 ]
    [ "$(own '.userDescription | length')" = 100 ]
}

@test "ssh-key add: after the ones already let in" {
    run "$settings" ssh-key add "$KEY2"
    [ "$status" -eq 0 ]
    [ "$(own)" = "$(jq -nc --arg a "$KEY1" --arg b "$KEY2" '{ sshAuthorizedKeys: [$a, $b] }')" ]
    shared_untouched
}

@test "ssh-key add: the first key of a machine that had none" {
    echo '{ "sshAuthorizedKeys": [] }' >"$own"
    run "$settings" ssh-key add "$KEY2"
    [ "$(own)" = "$(jq -nc --arg b "$KEY2" '{ sshAuthorizedKeys: [$b] }')" ]
}

@test "ssh-key add: the same key under another name is already there" {
    run "$settings" ssh-key add "${KEY1% *} another@name"
    [ "$status" -eq 0 ]
    [ "$output" = "That key is already let in." ]
    [ ! -e "$own" ]
    # And with no name at all.
    run "$settings" ssh-key add "${KEY1% *}"
    [ "$output" = "That key is already let in." ]
}

@test "ssh-key add: what isn't a public key is refused" {
    local bad
    for bad in "hello" "ssh-ed25519" "ssh-ed25519 AAAAnotakey name" "ssh-dsa ${KEY2#* }" \
        "$KEY2"$'\n'"$KEY1" "command=\"sh\" $KEY2" "ssh-ed25519 AAAA*C3 name" "x$KEY2"; do
        run "$settings" ssh-key add "$bad"
        [ "$status" -eq 1 ]
        [ "$output" = "succubi-settings: that isn't an SSH public key (one line, as in a .pub file: 'ssh-ed25519 AAAA... name')." ]
    done
    [ ! -e "$own" ]
}

@test "ssh-key remove: the one with that number" {
    jq --arg a "$KEY1" --arg b "$KEY2" -n '{ sshAuthorizedKeys: [$a, $b, "ssh-ed25519 AAAAthird c"] }' >"$own"
    run "$settings" ssh-key remove 2
    [ "$status" -eq 0 ]
    [ "$(own)" = "$(jq -nc --arg a "$KEY1" '{ sshAuthorizedKeys: [$a, "ssh-ed25519 AAAAthird c"] }')" ]
    run "$settings" ssh-key remove 2
    [ "$(own '.sshAuthorizedKeys | length')" = 1 ]
}

@test "ssh-key remove: the last one leaves an empty list, for this machine" {
    run "$settings" ssh-key remove 1
    [ "$status" -eq 0 ]
    [ "$(own)" = '{"sshAuthorizedKeys":[]}' ]
    shared_untouched
}

@test "ssh-key remove: a number no key has is refused" {
    local bad
    for bad in 0 2 -1 one 1x 01 ""; do
        run "$settings" ssh-key remove "$bad"
        [ "$status" -eq 1 ]
        [ "$output" = "succubi-settings: there's no key $bad: 1 key(s) are let in (\`succubi-settings show\` numbers them)." ]
    done
    [ ! -e "$own" ]
}

# --- --all ---

@test "--all: saved in the shared file, and the machine gets no file of its own" {
    run "$settings" --all timezone America/Sao_Paulo
    [ "$status" -eq 0 ]
    [ "$output" = 'Saved for every machine that has no value of its own (~/succubi-os/user.json). Run `deploy` to apply it.' ]
    [ "$(jq -r .timeZone "$shared")" = America/Sao_Paulo ]
    [ "$(jq -r .username "$shared")" = tester ]
    [ ! -e "$own" ]
}

@test "--all: it's the shared value that counts, not this machine's" {
    echo '{ "timeZone": "Asia/Tokyo" }' >"$own"
    run "$settings" --all timezone Europe/Lisbon
    [ "$output" = "The time zone is already Europe/Lisbon." ]
    run "$settings" --all timezone Asia/Tokyo
    [ "$(jq -r .timeZone "$shared")" = Asia/Tokyo ]

    jq --arg key "$KEY2" -n '{ sshAuthorizedKeys: [$key] }' >"$own"
    run "$settings" --all ssh-key add "$KEY2"
    [ "$(jq -c '.sshAuthorizedKeys | length' "$shared")" = 2 ]
    run "$settings" --all ssh-key remove 1
    [ "$(jq -c .sshAuthorizedKeys "$shared")" = "$(jq -nc --arg key "$KEY2" '[$key]')" ]
}

# --- What can't be changed ---

@test "a setting the machine's variables.nix sets is refused, except for the others with --all" {
    deployed '.overridden = ["sshAuthorizedKeys"]'
    run "$settings" ssh-key add "$KEY2"
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: on this machine, ~/succubi-os/hosts/$host/variables.nix sets sshAuthorizedKeys itself; change it there (or, for the other machines, with --all)." ]
    run "$settings" ssh-key remove 1
    [ "$status" -eq 1 ]
    [ ! -e "$own" ]
    run "$settings" --all ssh-key add "$KEY2"
    [ "$status" -eq 0 ]
    [ "$(jq '.sshAuthorizedKeys | length' "$shared")" = 2 ]
    # The settings it doesn't set are as free as ever.
    run "$settings" timezone Asia/Tokyo
    [ "$status" -eq 0 ]
}

@test "each setting is checked under its own name" {
    deployed '.overridden = ["userDescription", "timeZone", "defaultLocale"]'
    run "$settings" name Someone
    [[ $output == *"sets userDescription itself"* ]]
    run "$settings" timezone Asia/Tokyo
    [[ $output == *"sets timeZone itself"* ]]
    run "$settings" locale pt_BR
    [[ $output == *"sets defaultLocale itself"* ]]
    [ ! -e "$own" ]
    run "$settings" ssh-key add "$KEY2"
    [ "$status" -eq 0 ]
}

@test "username: never changed here" {
    run "$settings" username someone
    [ "$status" -eq 1 ]
    [[ $output == "succubi-settings: the username is chosen when installing:"* ]]
    shared_untouched
    [ ! -e "$own" ]
}

# --- The files ---

@test "in the OS's own repo, a new file is made known to git, and nothing is committed" {
    git -C "$repo" init --quiet
    git -C "$repo" add user.json
    git -C "$repo" commit --quiet -m first
    run "$settings" timezone Asia/Tokyo
    [ "$status" -eq 0 ]
    [ "$(git -C "$repo" status --porcelain)" = " A hosts/$host/user.json" ]
    [ "$(git -C "$repo" rev-list --count HEAD)" = 1 ]
}

# A config repo as the installer leaves one: committed, SuccubiOS in its
# lock, and no name for git to commit as.
config_repo() {
    echo '{ "nodes": { "succubi-os": { "locked": { "rev": "0" } } } }' >"$repo/flake.lock"
    unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
    git -C "$repo" init --quiet
    git -C "$repo" add -A
    git -C "$repo" -c user.name=root -c user.email=root@localhost commit --quiet -m "as installed"
}
subject() { git -C "$repo" log -1 --format='%s|%an'; }

# The bar said "Running uncommitted changes" for good after any setting
# was changed and deployed: nothing ever committed it.
@test "in a config repo, a setting is committed, and nothing is left uncommitted" {
    config_repo
    run "$settings" timezone Asia/Tokyo
    [ "$status" -eq 0 ]
    [ "$output" = "Saved for this machine (~/succubi-os/hosts/$host/user.json). Run \`deploy\` to apply it." ]
    [ "$(git -C "$repo" status --porcelain)" = "" ]
    [ "$(subject)" = "Settings: time zone|SuccubiOS" ]
    run "$settings" --all name "Someone Else"
    [ "$status" -eq 0 ]
    [ "$(git -C "$repo" status --porcelain)" = "" ]
    [ "$(subject)" = "Settings: name|SuccubiOS" ]
    [ "$(git -C "$repo" rev-list --count HEAD)" = 3 ]
}

@test "the commit has the setting's file only, under the user's own name if git has one" {
    config_repo
    git -C "$repo" config user.name Maria
    git -C "$repo" config user.email maria@example.org
    echo mine >"$repo/staged"
    echo mine >"$repo/untracked"
    echo '{ }' >"$repo/known.nix"
    git -C "$repo" add staged
    git -C "$repo" add -N known.nix
    echo ' ' >>"$repo/flake.lock"
    run "$settings" timezone Asia/Tokyo
    [ "$status" -eq 0 ]
    [ "$(subject)" = "Settings: time zone|Maria" ]
    [ "$(git -C "$repo" show --format= --name-only HEAD)" = "hosts/$host/user.json" ]
    [ "$(git -C "$repo" status --porcelain | sort)" = "$(printf '%s\n' ' A known.nix' ' M flake.lock' '?? untracked' 'A  staged' | sort)" ]
}

@test "with commitSettings off, nothing is committed in a config repo either" {
    config_repo
    grep -qx 'commit_settings=1' "$settings"
    sed -i 's/^commit_settings=1$/commit_settings=0/' "$settings"
    run "$settings" timezone Asia/Tokyo
    [ "$status" -eq 0 ]
    [ "$(git -C "$repo" status --porcelain)" = " A hosts/$host/user.json" ]
    [ "$(git -C "$repo" rev-list --count HEAD)" = 1 ]
}

@test "a commit that fails is said, and the setting is saved all the same" {
    config_repo
    printf '#!%s\necho "no commits today"; exit 1\n' "$BASH" >"$repo/.git/hooks/pre-commit"
    chmod +x "$repo/.git/hooks/pre-commit"
    run "$settings" timezone Asia/Tokyo
    [ "$status" -eq 0 ]
    [[ $output == *"couldn't be committed in ~/succubi-os"*"no commits today"* ]]
    [[ $output == *"Saved for this machine"* ]]
    [ "$(own .timeZone)" = '"Asia/Tokyo"' ]
}

@test "a ~/succubi-os git can't be told about is no reason to stop" {
    mkdir "$repo/.git"
    run "$settings" timezone Asia/Tokyo
    [ "$status" -eq 0 ]
    [ "$(own .timeZone)" = '"Asia/Tokyo"' ]
    [[ $output == "Saved for this machine"* ]]
}

@test "a machine with no folder in hosts/ is told so" {
    rmdir "$repo/hosts/$host"
    run "$settings" timezone Asia/Tokyo
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: this machine ($host) has no folder in ~/succubi-os/hosts." ]
}

@test "a user.json that isn't JSON is said, and left as it is" {
    local file
    for file in "$own" "$shared"; do
        echo '{ "timeZone": "Asia/Tokyo" "userDescription": "x" }' >"$file"
        cp "$file" "$T/broken"
        run "$settings" show
        [ "$status" -eq 1 ]
        [[ $output == "succubi-settings: $file isn't JSON as user.json has it"* ]]
        run "$settings" --all timezone America/Sao_Paulo
        [ "$status" -eq 1 ]
        cmp -s "$file" "$T/broken"
        rm "$file"
        cp "$T/shared.before" "$shared"
    done
}

@test "a user.json that's JSON but not settings is refused the same" {
    echo '["Asia/Tokyo"]' >"$own"
    run "$settings" timezone America/Sao_Paulo
    [ "$status" -eq 1 ]
    [[ $output == *"isn't JSON as user.json has it"* ]]
    [ "$(cat "$own")" = '["Asia/Tokyo"]' ]
}

# What a new install has: the installer writes the machine's own user.json,
# without sshAuthorizedKeys, and no shared one. Every command stopped at
# "user.json not found" there, the settings window's pages with them.
new_install() {
    rm "$shared"
    echo '{ "username": "maria", "userDescription": "Maria", "timeZone": "Europe/Lisbon", "defaultLocale": "en_US.UTF-8" }' >"$own"
    mkdir -p "$FAKE_RUN/current-system/etc/succubios"
    jq '. + { sshAuthorizedKeys: [], overridden: [] }' "$own" >"$FAKE_RUN/current-system/etc/succubios/user.json"
}

@test "no shared user.json: the machine's own is shown, with nothing left to deploy" {
    new_install
    run "$settings" show
    [ "$status" -eq 0 ]
    [ "$output" = "Name        Maria
Time zone   Europe/Lisbon
Language    en_US.UTF-8
SSH keys    none (no SSH server)
Username    maria" ]
    run "$settings" show --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '[.pending, .saved.sshAuthorizedKeys]' <<<"$output")" = '[[],[]]' ]
}

@test "no shared user.json: a change goes to the machine's own, and makes no shared one" {
    new_install
    run "$settings" timezone Asia/Tokyo
    [ "$status" -eq 0 ]
    [ "$(own '[.username, .timeZone]')" = '["maria","Asia/Tokyo"]' ]
    [ ! -e "$shared" ]
}

@test "no shared user.json: --all makes it, with what was asked and no more" {
    new_install
    run "$settings" --all timezone Asia/Tokyo
    [ "$status" -eq 0 ]
    [ "$(jq -c . "$shared")" = '{"timeZone":"Asia/Tokyo"}' ]
}

@test "no user.json at all: the OS's defaults" {
    rm "$shared"
    run "$settings" show
    [ "$status" -eq 0 ]
    [[ $output == *"Time zone   UTC"* ]]
    [[ $output == *"Username    user" ]]
}

@test "no shared user.json and no folder for this machine: said, whatever was asked" {
    rm "$shared"
    rmdir "$repo/hosts/$host"
    run "$settings" show
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: this machine ($host) has no folder in ~/succubi-os/hosts." ]
    run "$settings" --all timezone Asia/Tokyo
    [ "$status" -eq 1 ]
}

# --- The command line ---

@test "timezones and locales: every value, one a line" {
    run "$settings" timezones
    [ "$status" -eq 0 ]
    [ "${#lines[@]}" -gt 400 ]
    grep -qx America/Sao_Paulo <<<"$output"
    grep -qx Brazil/East <<<"$output"
    [ "$output" = "$(sort -u <<<"$output")" ]
    run "$settings" locales
    [ "$status" -eq 0 ]
    [ "${#lines[@]}" -gt 200 ]
    grep -qx pt_BR.UTF-8 <<<"$output"
    # Nothing but language_COUNTRY.UTF-8: no C, no POSIX, no "translit_combining".
    ! grep -qvxE '[a-z]{2,3}_[A-Z]{2}\.UTF-8' <<<"$output"
}

@test "-h: how it's used" {
    run "$settings" -h
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "Usage: succubi-settings [--all] [COMMAND]" ]
    run "$settings" --help
    [ "$status" -eq 0 ]
    [[ $output == *"ssh-key remove N"* ]]
}

@test "an unknown command: how it's used, as an error" {
    run --separate-stderr "$settings" timezon Asia/Tokyo
    [ "$status" -eq 2 ]
    [ -z "$output" ]
    [[ $stderr == "Usage: succubi-settings"* ]]
}

@test "a setting takes exactly one value" {
    run "$settings" name Two Words
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: name takes one value (in quotes if it has spaces)." ]
    run "$settings" timezone
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: timezone takes one value (in quotes if it has spaces)." ]
    run "$settings" locale
    [ "$status" -eq 1 ]
    [ ! -e "$own" ]
}

@test "ssh-key: add or remove, with one value" {
    local wrong='succubi-settings: it'"'"'s `ssh-key add '"'"'KEY'"'"'` or `ssh-key remove N`.'
    run "$settings" ssh-key
    [ "$status" -eq 1 ]
    [ "$output" = "$wrong" ]
    run "$settings" ssh-key add
    [ "$output" = "$wrong" ]
    run "$settings" ssh-key add ssh-ed25519 AAAA name
    [ "$output" = "$wrong" ]
    run "$settings" ssh-key list 1
    [ "$output" = "$wrong" ]
    run "$settings" ssh-key remove
    [ "$status" -eq 1 ]
    [ ! -e "$own" ]
}

# --- The channel ---

# channel_repo URL: a config repo that follows URL, and a `nix` that updates
# its lock as the real one does: the branch flake.nix names, at a commit
# of that branch's.
channel_repo() {
    # GitHub, as git sees it: a commit on main and another one on dev.
    if [ ! -e "$T/os" ]; then
        git init --quiet --initial-branch=main "$T/os"
        commit "$T/os" "stable"
        git -C "$T/os" checkout --quiet -b dev
        commit "$T/os" "unstable"
        git -C "$T/os" checkout --quiet main
        git config --global "url.$T/os.insteadOf" https://github.com/hellenast/succubi-os
    fi
    cat >"$repo/flake.nix" <<NIX
{
  # inputs.succubi-os.url = "github:somebody/else"; is only a comment.
  inputs = {
    succubi-os.url = "$1"; # the OS
    other.url = "github:hellenast/succubi-os";
  };
}
NIX
    config_repo
    stub nix '
        echo "nix $*" >>"$LOG/nix"
        if [ -e "$LOG/offline" ]; then echo garbage >"${@: -1}/flake.lock"; echo "error: unable to download" >&2; exit 1; fi
        ref=$(sed -nE "s|^    succubi-os.url = \"github:hellenast/succubi-os/?([^\"]*)\".*|\1|p" "${@: -1}/flake.nix")
        jq -n --arg ref "$ref" "{nodes: {\"succubi-os\": {locked: {rev: \"new-\(\$ref)\"}, original: {ref: \$ref}}}}" >"${@: -1}/flake.lock"'
}

@test "channel unstable: the branch and its newest commit, committed together; stable: back again" {
    channel_repo github:hellenast/succubi-os
    deployed '.channel = "stable"'
    cp "$repo/flake.nix" "$T/flake.before"
    run "$settings" channel
    [ "$output" = stable ]
    run "$settings" channel unstable
    [ "$status" -eq 0 ]
    [ "$output" = "Saved for every machine in this repo (~/succubi-os/flake.nix). Run \`deploy\` to apply it." ]
    [ "$(cat "$LOG/nix")" = "nix flake update succubi-os --override-input succubi-os github:hellenast/succubi-os/$(git -C "$T/os" rev-parse dev) --flake $repo" ]
    # That one address, and nothing else in the file.
    [ "$(diff "$T/flake.before" "$repo/flake.nix" | grep '^>')" = '>     succubi-os.url = "github:hellenast/succubi-os/dev"; # the OS' ]
    [ "$(diff "$T/flake.before" "$repo/flake.nix" | grep -c '^[<>]')" -eq 2 ]
    [ "$(jq -r '.nodes["succubi-os"].locked.rev' "$repo/flake.lock")" = new-dev ]
    [ "$(git -C "$repo" status --porcelain)" = "" ]
    [ "$(subject)" = "Settings: channel unstable|SuccubiOS" ]
    [ "$(git -C "$repo" show --format= --name-only HEAD | paste -sd' ' -)" = "flake.lock flake.nix" ]
    run "$settings" show
    [[ $output == *"Channel     unstable"* ]]
    [ "${lines[-1]}" = 'Not deployed yet: Channel. Run `deploy` to apply.' ]
    [ "$("$settings" show --json | jq -c '[.channel, .pending]')" = '["unstable",["channel"]]' ]

    run "$settings" channel stable
    [ "$status" -eq 0 ]
    cmp "$T/flake.before" "$repo/flake.nix"
    [ "$("$settings" show --json | jq -c '[.channel, .pending]')" = '["stable",[]]' ]
}

@test "channel: GitHub out of reach puts both files back, and says so" {
    channel_repo github:hellenast/succubi-os
    cp "$repo/flake.nix" "$repo/flake.lock" "$T"
    touch "$LOG/offline"
    run "$settings" channel unstable
    [ "$status" -eq 1 ]
    [ "${lines[-1]}" = "succubi-settings: couldn't get the unstable SuccubiOS from GitHub, so nothing was changed." ]
    [[ $output == *"unable to download"* ]]
    cmp "$T/flake.nix" "$repo/flake.nix"
    cmp "$T/flake.lock" "$repo/flake.lock"
    [ "$(git -C "$repo" rev-list --count HEAD)" = 1 ]
}

@test "channel: already so, not a channel, or one value too many changes nothing" {
    channel_repo github:hellenast/succubi-os/dev
    run "$settings" channel unstable
    [ "$status" -eq 0 ]
    [ "$output" = "The channel is already unstable." ]
    run "$settings" channel nightly
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: it's \`channel stable\` or \`channel unstable\`." ]
    run "$settings" channel stable now
    [ "$status" -eq 1 ]
    [ ! -e "$LOG/nix" ]
}

@test "channel: main by its name is stable; another branch or somebody's copy is left alone" {
    channel_repo github:hellenast/succubi-os/main
    [ "$("$settings" channel)" = stable ]
    local url
    for url in github:hellenast/succubi-os/v0.0.1 github:somebody/succubi-os; do
        sed -i "s|^    succubi-os.url = \"[^\"]*\"|    succubi-os.url = \"$url\"|" "$repo/flake.nix"
        [ "$("$settings" channel)" = other ]
        run "$settings" channel stable
        [ "$status" -eq 1 ]
        [ "$output" = "succubi-settings: ~/succubi-os/flake.nix names a SuccubiOS of its own, $url; change it there." ]
        run "$settings" show
        [[ $output == *"Channel     a SuccubiOS of its own (flake.nix)"* ]]
    done
    [ ! -e "$LOG/nix" ]
}

@test "channel: none on a machine built from a checkout, nor in the OS's own repo" {
    [ "$("$settings" channel)" = "" ]
    [ "$("$settings" show --json | jq .channel)" = null ]
    run "$settings" channel stable
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: ~/succubi-os has no flake.nix that names a SuccubiOS to follow." ]
    channel_repo github:hellenast/succubi-os
    mkdir -p "$T/checkout/.git"
    os_checkout "$settings" "$T/checkout"
    [ "$("$settings" channel)" = checkout ]
    run "$settings" channel unstable
    [ "$status" -eq 1 ]
    [[ $output == *"built from the SuccubiOS in $T/checkout"* ]]
    run "$settings" show
    [[ $output == *"Channel     none (built from a checkout)"* ]]
    [ ! -e "$LOG/nix" ]
}

@test "channel: not while a deploy runs" {
    channel_repo github:hellenast/succubi-os
    local state=${XDG_STATE_HOME:-$HOME/.local/state}/succubi-updates
    mkdir -p "$state"
    exec 7>"$state/deploy.lock"
    flock 7
    run "$settings" channel unstable
    exec 7>&-
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: a deploy is running; try again when it's done." ]
    [ "$("$settings" channel)" = stable ]
    # The lock's file stays behind a deploy, held by nobody.
    run "$settings" channel unstable
    [ "$status" -eq 0 ]
}

@test "channel: a system that doesn't say what it was built with has nothing waiting" {
    channel_repo github:hellenast/succubi-os/dev
    deployed
    [ "$("$settings" show --json | jq -c .pending)" = '[]' ]
}

@test "menu: 8 changes the channel" {
    channel_repo github:hellenast/succubi-os
    menu 8 nightly 8 unstable q
    [ "$status" -eq 0 ]
    [[ $output == *"it's \`channel stable\`"* ]]
    [ "$("$settings" channel)" = unstable ]
}

# --- The menu ---

# menu LINE...: the command with no arguments, and those lines typed.
menu() { run "$settings" < <(printf '%s\n' "$@"); }

@test "menu: what's saved, the choices, and q leaves" {
    menu q
    [ "$status" -eq 0 ]
    [ "$output" = "
Name        Tester
Time zone   Europe/Lisbon
Language    en_US.UTF-8
SSH keys    1) tester@laptop
Username    tester

1) Name   2) Time zone   3) Language   4) Add an SSH key   5) Remove an SSH key
6) Low-end PC   7) Modules   8) Channel   9) Keyboard   d) Deploy   q) Quit" ]
    [ ! -e "$LOG/deploy" ]
}

@test "menu: an empty line, or the end of what's typed, leaves too" {
    menu "" 2 Asia/Tokyo
    [ "$status" -eq 0 ]
    [ ! -e "$own" ]
    run "$settings" </dev/null
    [ "$status" -eq 0 ]
    [ "$(grep -c '^1) Name' <<<"$output")" -eq 1 ]
}

@test "menu: each setting, one after the other, and the list shows each change" {
    menu 1 Someone 2 Asia/Tokyo 3 pt_BR 4 "$KEY2" 5 1 q
    [ "$status" -eq 0 ]
    [ "$(own)" = "$(jq -nc --arg key "$KEY2" '{ userDescription: "Someone", timeZone: "Asia/Tokyo", defaultLocale: "pt_BR.UTF-8", sshAuthorizedKeys: [$key] }')" ]
    [ "$(grep -c '^Saved for this machine' <<<"$output")" -eq 5 ]
    [ "$(grep -c '^1) Name' <<<"$output")" -eq 6 ]
    [ "$(grep '^Time zone' <<<"$output" | tail -n 1)" = "Time zone   Asia/Tokyo" ]
    [ "$(grep '^SSH keys' <<<"$output" | tail -n 1)" = "SSH keys    1) ssh-ed25519 AAAAC3NzaC1lZDI1..." ]
}

@test "menu: a value that's refused is said, and the menu goes on" {
    menu 2 Nowhere 1 "" 3 xx 4 nope 5 9 2 Asia/Tokyo q
    [ "$status" -eq 0 ]
    [[ $output == *"'Nowhere' isn't a time zone"* ]]
    [[ $output == *"the name can't be empty"* ]]
    [[ $output == *"'xx' isn't a language"* ]]
    [[ $output == *"that isn't an SSH public key"* ]]
    [[ $output == *"there's no key 9"* ]]
    [ "$(own)" = '{"timeZone":"Asia/Tokyo"}' ]
}

@test "menu: what isn't a choice is said, and asked again" {
    menu x 0 q
    [ "$status" -eq 0 ]
    [ "$(grep -c '^Not one of the choices\.$' <<<"$output")" -eq 2 ]
    [ "$(grep -c '^1) Name' <<<"$output")" -eq 3 ]
}

@test "menu: what's typed ending at a value changes nothing" {
    local choice
    for choice in 1 2 3 4 5; do
        menu "$choice"
        [ "$status" -eq 0 ]
    done
    [ ! -e "$own" ]
    shared_untouched
}

@test "menu: d deploys, and that's the end of it" {
    menu 2 Asia/Tokyo d 2 Europe/Paris
    [ "$status" -eq 0 ]
    [ "$(cat "$LOG/deploy")" = "deploy " ]
    [ "$(own .timeZone)" = '"Asia/Tokyo"' ]
}

@test "menu: --all goes for what it saves too" {
    run "$settings" --all < <(printf '%s\n' 2 Asia/Tokyo q)
    [ "$status" -eq 0 ]
    [ "$(jq -r .timeZone "$shared")" = Asia/Tokyo ]
    [ ! -e "$own" ]
}

# --- the folder under its old name ---

@test "a machine that still has the repo as ~/nixos: saved there, and named so" {
    mv "$repo" "$HOME/nixos"
    run "$settings" timezone America/Sao_Paulo
    [ "$status" -eq 0 ]
    [ "$output" = "Saved for this machine (~/nixos/hosts/$host/user.json). Run \`deploy\` to apply it." ]
    [ "$(jq -c . "$HOME/nixos/hosts/$host/user.json")" = '{"timeZone":"America/Sao_Paulo"}' ]
    [ ! -e "$repo" ]
}

@test "with both folders, ~/succubi-os is the one saved into" {
    mkdir -p "$HOME/nixos/hosts/$host"
    cp "$shared" "$HOME/nixos/user.json"
    run "$settings" timezone America/Sao_Paulo
    [ "$output" = "Saved for this machine (~/succubi-os/hosts/$host/user.json). Run \`deploy\` to apply it." ]
    [ "$(own)" = '{"timeZone":"America/Sao_Paulo"}' ]
    [ ! -e "$HOME/nixos/hosts/$host/user.json" ]
}

# --- The low-end setting and the modules ---

# with_machine: this machine has settings of its own in the repo, as
# hosts/example has in the OS, and the system says which OS it was built
# from: the OS's module lists and the installer's script, whose rules the
# command reads. `nix` answers what the installer asks about a machine as
# its tests' stand-in does (fakes.bash), and the machine has its age key.
with_machine() {
    os=$FAKE_RUN/current-system/etc/succubios/os
    variables=$repo/hosts/$host/variables.nix
    mkdir -p "$os" "$T"/{fail,out,hook}
    cp -r --no-preserve=mode "$REPO/." "$os/"
    sed "s#^INSTALLED_AGE_KEY=.*#INSTALLED_AGE_KEY=$T/age-key#" "$FRESH_INSTALL" >"$os/fresh-install.sh"
    grep -q "^INSTALLED_AGE_KEY=$T/age-key" "$os/fresh-install.sh"
    cp --no-preserve=mode "$REPO/hosts/example/variables.nix" "$variables"
    : >"$T/age-key"
    stub nix "source '$BATS_TEST_DIRNAME/fakes.bash'; fake nix \"\$@\""
}

# The machine's disabledModules, on one line.
left_out() { awk '/disabledModules = \[/,/\];/' "$variables" | grep -oE '"[^"]+"' | tr -d '"' | paste -sd' ' -; }
low_line() { grep -E '^[[:space:]]*lowMemory = ' "$variables"; }
# What hosts/example leaves out, which the running system was built with.
example_off() { awk '/disabledModules = \[/,/\];/' "$REPO/hosts/example/variables.nix" | grep -oE '"[^"]+"' | jq -Rnc '[inputs | fromjson]'; }
as_example() { deployed ". + { lowMemory: false, disabledModules: $(example_off) }"; }

@test "low-end on: the machine's own lowMemory, and waiting for a deploy" {
    with_machine
    as_example
    run "$settings" low-end on
    [ "$status" -eq 0 ]
    [ "$output" = "Saved for this machine (~/succubi-os/hosts/$host/variables.nix). Run \`deploy\` to apply it." ]
    [ "$(low_line)" = '  lowMemory = true;' ]
    run "$settings" show --json
    [ "$(jq -c '[.lowMemory, .pending]' <<<"$output")" = '[true,["lowMemory"]]' ]
    run "$settings" show
    [[ $output == *"Low-end PC  on"* ]]
    [[ $output == *"Not deployed yet: Low-end PC. Run \`deploy\` to apply."* ]]
    # And off again: nothing left to deploy.
    run "$settings" low-end off
    [ "$status" -eq 0 ]
    [ "$(low_line)" = '  lowMemory = false;' ]
    run "$settings" show --json
    [ "$(jq -c '[.lowMemory, .pending]' <<<"$output")" = '[false,[]]' ]
}

@test "low-end: already so says so and writes nothing; anything but on or off is refused" {
    with_machine
    cp "$variables" "$T/before"
    run "$settings" low-end off
    [ "$status" -eq 0 ]
    [ "$output" = "The low-end settings are already off." ]
    run "$settings" low-end maybe
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: it's \`low-end on\` or \`low-end off\`." ]
    run "$settings" low-end
    [ "$status" -eq 1 ]
    cmp "$variables" "$T/before"
}

@test "low-end on: a machine whose file has no line for it gets one" {
    with_machine
    sed -i '/^  lowMemory = /d' "$variables"
    run "$settings" low-end on
    [ "$status" -eq 0 ]
    [ "$(grep -A1 -E '^  isLaptop = ' "$variables" | tail -n 1)" = '  lowMemory = true;' ]
}

@test "module off: out with what needs it, and said so; on: in with what it needs" {
    with_machine
    as_example
    run "$settings" module on gaming/trainers
    [ "$status" -eq 0 ]
    run "$settings" module off gaming/steam
    [ "$status" -eq 0 ]
    [ "$output" = "Also switched off, as it needs gaming/steam: gaming/trainers
Saved for this machine (~/succubi-os/hosts/$host/variables.nix). Run \`deploy\` to apply it." ]
    [[ " $(left_out) " == *" gaming/steam.nix "* ]]
    [[ " $(left_out) " == *" gaming/trainers.nix "* ]]
    # With the .nix or without: the same module.
    run "$settings" module on gaming/vr.nix
    [ "$status" -eq 0 ]
    [ "$output" = "Also switched on, as gaming/vr needs it: gaming/steam
Saved for this machine (~/succubi-os/hosts/$host/variables.nix). Run \`deploy\` to apply it." ]
    [[ " $(left_out) " != *" gaming/steam.nix "* ]]
    [[ " $(left_out) " != *" gaming/vr.nix "* ]]
    run "$settings" show --json
    [ "$(jq -c .pending <<<"$output")" = '["modules"]' ]
    run "$settings" show
    [[ $output == *"Modules     $(left_out | wc -w) left out (\`succubi-settings modules\` lists them)"* ]]
    [[ $output == *"Not deployed yet: Modules. Run \`deploy\` to apply."* ]]
}

@test "module: already so says so and writes nothing" {
    with_machine
    cp "$variables" "$T/before"
    run "$settings" module on gaming/steam
    [ "$status" -eq 0 ]
    [ "$output" = "gaming/steam is already on." ]
    run "$settings" module off gaming/vr
    [ "$output" = "gaming/vr is already off." ]
    cmp "$variables" "$T/before"
}

@test "module: one that's always installed, one that isn't a module, and a word that's neither on nor off" {
    with_machine
    cp "$variables" "$T/before"
    run "$settings" module off system/boot
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: system/boot is always installed: the system doesn't work without it." ]
    run "$settings" module on gaming/nothing
    [ "$status" -eq 1 ]
    [ "$output" = 'succubi-settings: "gaming/nothing.nix" isn'"'"'t a module of SuccubiOS or of this config (as in "gaming/steam.nix").' ]
    run "$settings" module sideways gaming/steam
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: it's \`module on NAME\` or \`module off NAME\`." ]
    run "$settings" module on
    [ "$status" -eq 1 ]
    cmp "$variables" "$T/before"
}

@test "module on: what needs the secrets, on a machine with no age key, is refused by that" {
    with_machine
    rm "$T/age-key"
    cp "$variables" "$T/before"
    run "$settings" module on network/protonvpn
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: network/protonvpn can't be installed: it needs system/secrets (this computer has no age key ($T/age-key))." ]
    cmp "$variables" "$T/before"
    # With the key, both.
    : >"$T/age-key"
    run "$settings" module on network/protonvpn
    [ "$status" -eq 0 ]
    [[ $output == "Also switched on, as network/protonvpn needs it: system/secrets"* ]]
    [[ " $(left_out) " != *" system/secrets.nix "* ]]
}

@test "modules --json: each with what's saved and what the system runs, and the ones that differ" {
    with_machine
    as_example
    run "$settings" module off gaming/steam
    run "$settings" module on gaming/heroic
    run "$settings" modules --json
    [ "$status" -eq 0 ]
    d() { jq -c "$1" <<<"$output"; }
    [ "$(d .host)" = "\"$host\"" ]
    [ "$(d '.modules[] | select(.key == "gaming/steam.nix") | [.on, .deployed, .group, (.description | startswith("Steam"))]')" = '[false,true,"Gaming",true]' ]
    [ "$(d '.modules[] | select(.key == "gaming/heroic.nix") | [.on, .deployed]')" = '[true,false]' ]
    [ "$(d '.modules[] | select(.key == "gaming/vr.nix") | [.on, .deployed, .needs]')" = '[false,false,["gaming/steam.nix"]]' ]
    [ "$(d .pending)" = '["gaming/steam.nix","gaming/heroic.nix"]' ]
    # Nothing that's always installed.
    [ "$(d '.modules | map(select(.key == "system/boot.nix")) | length')" = 0 ]
}

@test "low-end and module: the machine's variables.nix is committed in a config repo" {
    with_machine
    as_example
    config_repo
    run "$settings" low-end on
    [ "$status" -eq 0 ]
    [ "$(subject)" = "Settings: low-end PC on|SuccubiOS" ]
    run "$settings" module off gaming/steam
    [ "$status" -eq 0 ]
    [ "$(subject)" = "Settings: gaming/steam off|SuccubiOS" ]
    [ "$(git -C "$repo" show --format= --name-only HEAD)" = "hosts/$host/variables.nix" ]
    [ "$(git -C "$repo" status --porcelain)" = "" ]
}

@test "modules --json: also with no shared user.json, as on a new install" {
    with_machine
    as_example
    mv "$shared" "$own"
    run "$settings" modules --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '[.pending, (.modules | length > 0)]' <<<"$output")" = '[[],true]' ]
}

@test "modules --json: on a system that doesn't say what it was built with, none is known to differ" {
    with_machine
    deployed
    run "$settings" modules --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '[.pending, (.modules | map(.deployed) | unique)]' <<<"$output")" = '[[],[null]]' ]
    run "$settings" show --json
    [ "$(jq -c .pending <<<"$output")" = '[]' ]
}

@test "modules: the list by group, with what's off and what isn't deployed marked" {
    with_machine
    as_example
    run "$settings" module off gaming/steam
    run "$settings" modules
    [ "$status" -eq 0 ]
    [[ $output == *"
Gaming
  [ ] gaming/steam  (not deployed yet)
"* ]]
    [[ $output == *"  [ ] gaming/vr
"* ]]
    [[ $output == *"  [x] desktop/audio
"* ]]
    [[ $output == *"
Not deployed yet: 1 of them. Run \`deploy\` to apply." ]]
    # The groups in the lists' order: the system's before the home's.
    [[ $output == *"desktop/audio"*"gaming/steam"*"home/"* ]]
}

@test "the low-end setting and the modules: not on a system from before it carried the installer's rules" {
    with_machine
    rm -r "$os"
    run "$settings" low-end on
    [ "$status" -eq 1 ]
    [[ $output == "succubi-settings: this system doesn't have the installer's rules yet"*"run \`deploy\` once, then this again." ]]
    run "$settings" modules
    [ "$status" -eq 1 ]
    # Who uses the machine is still there to see, without the two lines.
    run "$settings" show
    [ "$status" -eq 0 ]
    [[ $output != *"Low-end PC"* ]]
    [[ $output != *"Modules"* ]]
    run "$settings" show --json
    [ "$(jq -c '[.lowMemory, .disabledModules]' <<<"$output")" = '[null,null]' ]
}

@test "the low-end setting and the modules: not on a machine with no settings of its own in the repo" {
    with_machine
    rm "$variables"
    run "$settings" module off gaming/steam
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: this machine ($host) has no variables.nix in ~/succubi-os/hosts/$host." ]
}

@test "show: a variables.nix that doesn't evaluate still shows who uses the machine" {
    with_machine
    echo '# BROKEN' >>"$variables"
    run --separate-stderr "$settings" show
    [ "$status" -eq 0 ]
    [[ $output == *"Name        Tester"* ]]
    [[ $output != *"Low-end PC"* ]]
    # And nothing is said of the file: no complaint of a tool's own.
    [ -z "$stderr" ]
    run "$settings" low-end on
    [ "$status" -eq 1 ]
    [ "$output" = "succubi-settings: hosts/$host/variables.nix doesn't evaluate." ]
}

@test "menu: 6 sets the low-end settings, 7 lists the modules and switches one" {
    with_machine
    menu 6 on 7 gaming/steam off 7 '' q
    [ "$status" -eq 0 ]
    [ "$(low_line)" = '  lowMemory = true;' ]
    [[ " $(left_out) " == *" gaming/steam.nix "* ]]
    [[ $output == *"6) Low-end PC   7) Modules   8) Channel   9) Keyboard   d) Deploy   q) Quit"* ]]
    [[ $output == *"  [x] gaming/steam"* ]]
    [[ $output == *"Low-end PC  on"* ]]
    # What's refused is said, and the menu goes on.
    menu 6 maybe 7 system/boot off q
    [ "$status" -eq 0 ]
    [[ $output == *"it's \`low-end on\` or \`low-end off\`."* ]]
    [[ $output == *"system/boot is always installed"* ]]
}

# --- The keyboard ---

# The machine's three lines, as "layout|variant|model".
keyboard_lines() { sed -nE 's/^[[:space:]]*keyboard(Layout|Variant|Model) = "(.*)";$/\2/p' "$variables" | paste -sd'|' -; }
with_keyboard() { deployed '. + { lowMemory: false, keyboard: { layout: "us", variant: "", model: "" } }'; }

@test "keyboard: saved in the machine's settings, committed, and waiting for a deploy until it's put back" {
    with_machine
    with_keyboard
    config_repo
    console=$(grep 'consoleKeyMap = ' "$variables")
    run "$settings" keyboard br "" abnt2
    [ "$status" -eq 0 ]
    [ "$output" = "Saved for this machine (~/succubi-os/hosts/$host/variables.nix). Run \`deploy\` to apply it." ]
    [ "$(keyboard_lines)" = 'br||abnt2' ]
    # The disk's passphrase is typed with this one.
    [ "$(grep 'consoleKeyMap = ' "$variables")" = "$console" ]
    [ "$(subject)" = "Settings: keyboard br abnt2|SuccubiOS" ]
    run "$settings" show --json
    [ "$(jq -c '[.keyboard, .pending]' <<<"$output")" = '[{"layout":"br","variant":"","model":"abnt2"},["keyboard"]]' ]
    run "$settings" show
    [[ $output == *"Keyboard    br abnt2"* ]]
    [[ $output == *"Not deployed yet: Keyboard. Run \`deploy\` to apply."* ]]
    run "$settings" keyboard us
    [ "$status" -eq 0 ]
    [ "$(keyboard_lines)" = 'us||' ]
    run "$settings" show --json
    [ "$(jq -c .pending <<<"$output")" = '[]' ]
    run "$settings" keyboard us
    [ "$output" = "The keyboard is already that." ]
}

@test "keyboard: several layouts, each with its own variant or none" {
    with_machine
    run "$settings" keyboard us,br intl,
    [ "$status" -eq 0 ]
    [ "$(keyboard_lines)" = 'us,br|intl,|' ]
    run "$settings" keyboard us,br ,nodeadkeys
    [ "$status" -eq 0 ]
    [ "$(keyboard_lines)" = 'us,br|,nodeadkeys|' ]
}

@test "keyboard: what XKB doesn't have is refused, and nothing is written" {
    with_machine
    cp "$variables" "$T/before"
    refused() {
        local why=$1
        shift
        run "$settings" keyboard "$@"
        [ "$status" -eq 1 ]
        [[ $output == *"$why"* ]]
        cmp "$variables" "$T/before"
    }
    refused "'nope' isn't a keyboard layout" nope
    refused "Close to it: " brazil
    refused "'nope' isn't a variant of the layout us" us nope
    # A variant, but another layout's.
    refused "'intl' isn't a variant of the layout br" us,br ,intl
    refused "'nope' isn't a keyboard model" us "" nope
    refused "there are more variants than layouts" us intl,intl
    refused "isn't a keyboard layout, or up to four" us,br,de,fr,it
    refused "isn't a keyboard layout, or up to four" 'us"; x = "'
    refused "it's \`keyboard LAYOUT [VARIANT [MODEL]]\`"
}

@test "keyboards: every layout, with its variants under it" {
    run "$settings" keyboards
    [ "$status" -eq 0 ]
    [[ $output == *"
br  Portuguese (Brazil)
    "* ]]
    grep -qE '^    intl  English \(US, intl' <<<"$output"
}

@test "keyboard: a system built before it said its keyboard has nothing to compare with" {
    with_machine
    as_example
    run "$settings" keyboard br
    [ "$status" -eq 0 ]
    run "$settings" show --json
    [ "$(jq -c .pending <<<"$output")" = '[]' ]
}

@test "menu: 9 sets the keyboard" {
    with_machine
    menu 9 br '' abnt2 q
    [ "$status" -eq 0 ]
    [ "$(keyboard_lines)" = 'br||abnt2' ]
}
