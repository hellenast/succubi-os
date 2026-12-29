# Moving the SuccubiOS in a config repo's flake.lock to the newest one:
# shell functions, for the bar's Deploy (deploy-from-bar, nix.nix) and the
# channel's switch (succubi-settings, settings.nix).
#
# Nix on its own asks GitHub's API which commit is the newest, and GitHub
# answers an internet address 60 times an hour, counting everyone who
# shares it. After that `nix flake update` keeps the commit it last heard
# of, with a warning and no error, and a deploy would build the old system
# and say it's the latest. git has no such limit: it says which commit
# that is, and Nix is given it by name.
''
  # os_url REPO: the address REPO's flake.nix has for SuccubiOS. Nothing
  # for the OS's own repo, or where it's written some other way.
  os_url() {
    if [ -f "$1/flake.nix" ]; then
      sed -nE '/^[^#]*succubi-os\.url[[:space:]]*=[[:space:]]*"/{s/^[^"]*"([^"]*)".*/\1/p;q}' "$1/flake.nix"
    fi
  }

  # os_update REPO: the newest commit of that address in its flake.lock,
  # which goes on naming the branch. An address that isn't a branch on
  # GitHub (a commit, somebody's folder) is left to Nix.
  os_update() {
    local source refs pin=()
    if [[ $(os_url "$1") =~ ^github:([^/?]+/[^/?]+)(/([^?]+))?$ ]]; then
      source=''${BASH_REMATCH[1]}
      if ! refs=$(GIT_TERMINAL_PROMPT=0 timeout 60 git ls-remote "https://github.com/$source" \
        "''${BASH_REMATCH[3]:+refs/heads/}''${BASH_REMATCH[3]:-HEAD}" 2>&1); then
        echo "$refs"
        return 1
      fi
      if [[ $refs =~ (^|$'\n')([0-9a-f]{40})[[:space:]] ]]; then
        pin=(--override-input succubi-os "github:$source/''${BASH_REMATCH[2]}")
      fi
    fi
    nix flake update succubi-os "''${pin[@]}" --flake "$1"
  }
''
