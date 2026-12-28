#!/usr/bin/env bats
# `gh-git-credential` (modules/apps/dev.nix): git's helper for GitHub,
# which gives gh the token from the secrets' env file when it isn't in the
# environment. Only fish exports it, so git run from the bar's Deploy or
# succubi-updates couldn't pull a private config repo ("could not read
# Username for 'https://github.com'").

load helpers

setup() {
    common_setup
    unset GH_TOKEN GITHUB_TOKEN
    envfile=$T/env
    # gh's stand-in: what it was asked, and the token it would sign in with.
    stub gh 'printf "%s|GH_TOKEN=%s|GITHUB_TOKEN=%s\n" "$*" "${GH_TOKEN-unset}" "${GITHUB_TOKEN-unset}"'
    helper=$(testable "$TOOL_GH_CREDENTIAL")
}

@test "gh-git-credential: outside fish, the token comes from the env file" {
    printf '# tokens\nSONAR_TOKEN=other\nGH_TOKEN=github_pat_one\n' >"$envfile"
    run "$helper" "$envfile" get
    [ "$status" -eq 0 ]
    [ "$output" = "auth git-credential get|GH_TOKEN=github_pat_one|GITHUB_TOKEN=unset" ]
}

@test "gh-git-credential: reads the lines the way fish does" {
    printf 'export GH_TOKEN = "quoted"  \nGITHUB_TOKEN='"'single'"'\n  #GH_TOKEN=commented\n' >"$envfile"
    run "$helper" "$envfile" get
    [ "$status" -eq 0 ]
    [ "$output" = "auth git-credential get|GH_TOKEN=quoted|GITHUB_TOKEN=single" ]
}

@test "gh-git-credential: the last line for a key wins, also without a final newline" {
    printf 'GH_TOKEN=first\nGH_TOKEN=last' >"$envfile"
    run "$helper" "$envfile" get
    [ "$output" = "auth git-credential get|GH_TOKEN=last|GITHUB_TOKEN=unset" ]
}

@test "gh-git-credential: a token already set is left as it is" {
    printf 'GH_TOKEN=from-file\n' >"$envfile"
    GH_TOKEN=from-shell run "$helper" "$envfile" store
    [ "$output" = "auth git-credential store|GH_TOKEN=from-shell|GITHUB_TOKEN=unset" ]
}

@test "gh-git-credential: no env file (secrets never set up): gh as it was" {
    run "$helper" "$T/missing" get
    [ "$status" -eq 0 ]
    [ "$output" = "auth git-credential get|GH_TOKEN=unset|GITHUB_TOKEN=unset" ]
}
