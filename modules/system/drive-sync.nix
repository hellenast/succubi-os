# `drive-sync`: brings folders on this machine in line with folders on
# Proton Drive, so every machine has the same files without them being
# in the repo (they're in the backups instead). Which ones is
# backupSyncFolders (variables.nix):
#
#   Wallpapers  -> ~/Pictures/Wallpapers
#
# `deploy` (system/nix.nix) and the bar's Deploy button run it after
# every deploy; it can also be run by hand.
#
# Proton's listing gives each file's SHA-1 and size, so only files that
# are new or changed on the Drive are downloaded, and a deploy with
# nothing new spends a few listings on it. A file deleted from the Drive
# is deleted here too, but only one this script brought in; anything
# copied into those folders by hand stays. A folder missing from the
# Drive counts as empty; one that can't be listed (offline, not signed
# in) is skipped, so a network hiccup never deletes anything.
#
# What was changed here stays as it is: a file that was edited, replaced,
# renamed or deleted on this machine since the last sync isn't
# overwritten, brought back or deleted. The sync only says so, until the
# Drive has the same. For that it writes down each file as it left it:
#
#   ~/.local/state/drive-sync/state-<folder>.tsv
#     name <TAB> what the Drive had <TAB> SHA-1 of the file here
#
# A file deleted here does come back once the Drive has a newer version of
# it. `drive-sync --from-drive` gives up what was changed here and takes
# the Drive's. What it replaces or deletes that way is moved to
# ~/.local/state/drive-sync/replaced/<folder>/, as is any file whose
# history isn't known (synced before those records existed).
#
# Uses the same Proton sign-in as the backups. A machine that isn't
# signed in, or is offline, says so and carries on: it never fails the
# deploy.
#
# A file of its own, not a module: system/backup.nix has it from here,
# and so do the scripts' tests (flake.nix's scriptTools), which bring a
# stand-in for `proton-drive`.
{ pkgs, folders, runtimeInputs ? [ ] }:

let
  inherit (pkgs) lib;
in
pkgs.writeShellApplication {
  name = "drive-sync";
  runtimeInputs = [ pkgs.jq pkgs.coreutils pkgs.gnugrep ] ++ runtimeInputs;
  text = ''
    # --check: only work out what a sync would do, without downloading
    # or deleting anything, and print it as JSON for the bar's update
    # icon (succubi-updates, system/nix.nix), each name prefixed with its
    # folder ("Wallpapers/W7.jpg"):
    #   {"added": [names], "changed": [names], "removed": [names]}
    # or {"unavailable": true} when the Drive can't be reached. What's
    # kept as it is here isn't in it: nothing is waiting.
    check=false from_drive=false
    case "''${1:-}" in
      "") ;;
      --check) check=true ;;
      --from-drive) from_drive=true ;;
      *) echo "Usage: drive-sync [--check | --from-drive]" >&2; exit 2 ;;
    esac

    state="''${XDG_STATE_HOME:-$HOME/.local/state}/drive-sync"
    mkdir -p "$state"

    added=() changed=() removed=() kept=()   # "folder<TAB>name", for the plan
    declare -A signature                     # what the Drive has, by the same
    declare -A aside                         # replaced ones to keep a copy of
    reachable=false
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT

    sha1() { sha1sum < "$1" | cut -d' ' -f1; }

    # plan <name> <remote> <local>: what syncing that folder would do,
    # appended to the arrays above. Returns 1 when it can't be listed.
    plan() {
      local folder=$1 remote=$2 dir=$3 parent base listing remote_files="" name sha size sig here key
      local -A was_there=() was_here=() on_drive=()
      parent=''${remote%/*} base=''${remote##*/}
      if ! listing=$(proton-drive filesystem list -j "$parent" 2> /dev/null); then
        return 1
      fi
      reachable=true
      if echo "$listing" | jq -e --arg b "$base" 'any(.[]; .type == "folder" and .name.value == $b)' > /dev/null; then
        if ! listing=$(proton-drive filesystem list -j "$remote" 2> /dev/null); then
          return 1
        fi
        # "name<TAB>sha1<TAB>size", files only, names that decrypted. A
        # "-" for no SHA-1: `read` would skip an empty field.
        remote_files=$(echo "$listing" | jq -r '.[] | select(.type == "file" and .name.ok)
          | [.name.value, (.activeRevision.claimedDigests.sha1 // "-"), (.activeRevision.claimedSize // -1 | tostring)] | @tsv')
      fi

      # Each file as the last sync left it. Before there were such
      # records there was a list of names: those files came from the
      # Drive, but whether they were changed here since isn't known ("?").
      if [ -f "$state/state-$folder.tsv" ]; then
        while IFS=$'\t' read -r name sig here; do
          was_there[$name]=$sig was_here[$name]=$here
        done < "$state/state-$folder.tsv"
      elif [ -f "$state/synced-$folder.list" ]; then
        while IFS= read -r name; do
          [ -n "$name" ] || continue
          was_there[$name]="?" was_here[$name]="?"
        done < "$state/synced-$folder.list"
      fi

      : > "$tmp/state-$folder"
      while IFS=$'\t' read -r name sha size; do
        [ -n "$name" ] || continue
        key=$folder$'\t'$name
        on_drive[$name]=1
        sig=$sha
        [ "$sha" != - ] || sig=size:$size
        signature[$key]=$sig
        if [ ! -f "$dir/$name" ]; then
          # Deleted or renamed here, and the Drive has nothing newer.
          if [ "$from_drive" = false ] && [ "''${was_there[$name]:-}" = "$sig" ]; then
            kept+=("$key"$'\t'"deleted here")
            printf '%s\t%s\t%s\n' "$name" "$sig" "''${was_here[$name]}" >> "$tmp/state-$folder"
          else
            added+=("$key")
          fi
          continue
        fi
        here=$(sha1 "$dir/$name")
        if [ "$here" = "$sha" ] \
          || { [ "$sha" = - ] && [ "$(stat -L -c %s "$dir/$name")" = "$size" ]; } \
          || { [ "''${was_there[$name]:-}" = "$sig" ] && [ "''${was_here[$name]}" = "$here" ]; }; then
          printf '%s\t%s\t%s\n' "$name" "$sig" "$here" >> "$tmp/state-$folder"
        elif [ "$from_drive" = true ] || [ "''${was_here[$name]:-}" = "?" ]; then
          changed+=("$key")
          aside[$key]=1
        elif [ "''${was_here[$name]:-}" = "$here" ]; then
          changed+=("$key")
        else
          kept+=("$key"$'\t'"changed here")
          if [ -n "''${was_there[$name]:-}" ]; then
            printf '%s\t%s\t%s\n' "$name" "''${was_there[$name]}" "''${was_here[$name]}" >> "$tmp/state-$folder"
          fi
        fi
      done <<< "$remote_files"

      for name in "''${!was_there[@]}"; do
        [ -z "''${on_drive[$name]:-}" ] && [ -f "$dir/$name" ] || continue
        key=$folder$'\t'$name
        if [ "''${was_here[$name]}" = "$(sha1 "$dir/$name")" ]; then
          removed+=("$key")
        elif [ "$from_drive" = true ] || [ "''${was_here[$name]}" = "?" ]; then
          removed+=("$key")
          aside[$key]=1
        fi
        # Otherwise it was changed here: from now on it's this machine's.
      done
    }

    declare -A remotes dirs
    folders=()
    ${lib.concatMapStrings (f: ''
      folders+=(${lib.escapeShellArg f.name})
      remotes[${lib.escapeShellArg f.name}]=${lib.escapeShellArg f.remote}
      dirs[${lib.escapeShellArg f.name}]="${f.local}"
    '') folders}
    skipped=()
    for folder in "''${folders[@]}"; do
      mkdir -p "''${dirs[$folder]}"
      plan "$folder" "''${remotes[$folder]}" "''${dirs[$folder]}" || skipped+=("$folder")
    done

    if [ "$reachable" = false ]; then
      if [ "$check" = true ]; then
        echo '{"unavailable": true}'
      else
        echo "Proton Drive: not reachable or not signed in (proton-drive auth login); nothing synced."
      fi
      exit 0
    fi

    if [ "$check" = true ]; then
      list() { if [ $# -gt 0 ]; then printf '%s\n' "$@" | tr '\t' / | jq -R . | jq -cs .; else echo '[]'; fi; }
      jq -cn --argjson a "$(list "''${added[@]}")" --argjson c "$(list "''${changed[@]}")" \
        --argjson r "$(list "''${removed[@]}")" '{added: $a, changed: $c, removed: $r}'
      exit 0
    fi

    # --- Doing it ---
    # set_aside <folder> <name>: a copy of the file here, under a name
    # that's still free.
    set_aside() {
      local to=$state/replaced/$1 n=1
      mkdir -p "$to"
      local target=$to/$2
      while [ -e "$target" ]; do n=$((n + 1)) target=$to/$n-$2; done
      cp -L -- "''${dirs[$1]}/$2" "$target"
    }

    failed=0
    for entry in "''${added[@]}" "''${changed[@]}"; do
      folder=''${entry%%$'\t'*} name=''${entry#*$'\t'}
      dir=''${dirs[$folder]}
      # Into an empty folder first and then moved, so a download cut
      # short never leaves half a file where it would be picked up.
      # Names with a / in them are escaped in Proton paths.
      rm -rf "$tmp/dl" && mkdir "$tmp/dl"
      if proton-drive filesystem download -f remove "''${remotes[$folder]}/''${name//\//\\/}" "$tmp/dl" > /dev/null 2>&1 \
        && [ -f "$tmp/dl/$name" ]; then
        if [ -n "''${aside[$entry]:-}" ]; then set_aside "$folder" "$name"; fi
        here=$(sha1 "$tmp/dl/$name")
        mv -f "$tmp/dl/$name" "$dir/$name"
        printf '%s\t%s\t%s\n' "$name" "''${signature[$entry]}" "$here" >> "$tmp/state-$folder"
      else
        echo "$folder: couldn't download $name." >&2
        failed=$((failed + 1))
        # Still to be brought: the next sync finds it as this one did.
        if [ -f "$dir/$name" ]; then
          here="?"
          if [ -z "''${aside[$entry]:-}" ]; then here=$(sha1 "$dir/$name"); fi
          printf '%s\t%s\t%s\n' "$name" "?" "$here" >> "$tmp/state-$folder"
        fi
      fi
    done
    for entry in "''${removed[@]}"; do
      folder=''${entry%%$'\t'*} name=''${entry#*$'\t'}
      if [ -n "''${aside[$entry]:-}" ]; then set_aside "$folder" "$name"; fi
      rm -f "''${dirs[$folder]}/$name"
    done
    for folder in "''${folders[@]}"; do
      if printf '%s\n' "''${skipped[@]}" | grep -qxF -- "$folder"; then continue; fi
      cp "$tmp/state-$folder" "$state/state-$folder.tsv"
      rm -f "$state/synced-$folder.list"
    done

    # A line per folder: "Wallpapers: up to date." / "Wallpapers: 1 new, ...",
    # and one for what's kept as it is here.
    for folder in "''${folders[@]}"; do
      if printf '%s\n' "''${skipped[@]}" | grep -qxF -- "$folder"; then
        echo "$folder: couldn't be listed; skipped."
        continue
      fi
      a=0 c=0 r=0 k=""
      for e in "''${added[@]}"; do [ "''${e%%$'\t'*}" = "$folder" ] && a=$((a + 1)); done
      for e in "''${changed[@]}"; do [ "''${e%%$'\t'*}" = "$folder" ] && c=$((c + 1)); done
      for e in "''${removed[@]}"; do [ "''${e%%$'\t'*}" = "$folder" ] && r=$((r + 1)); done
      for e in "''${kept[@]}"; do
        IFS=$'\t' read -r in name why <<< "$e"
        if [ "$in" = "$folder" ]; then k+="''${k:+, }$name ($why)"; fi
      done
      if [ $((a + c + r)) -gt 0 ]; then
        echo "$folder: $a new, $c changed, $r removed."
      elif [ -z "$k" ]; then
        echo "$folder: up to date."
      fi
      if [ -n "$k" ]; then
        echo "$folder: left as on this machine, different on the Drive: $k."
      fi
    done
    [ "$failed" -eq 0 ] || echo "$failed file(s) couldn't be downloaded."

    if [ $(( ''${#added[@]} + ''${#changed[@]} + ''${#removed[@]} )) -gt 0 ]; then
      # The bar's update icon counts these changes: it stops now. Fails
      # quietly over SSH, with no user bus.
      systemctl --user start --no-block succubi-updates.service 2> /dev/null || true
    fi

    # A fresh install's first sync brings the wallpaper the machines
    # start on (defaultWallpaper in variables.nix). SuccubiOS picks it
    # right after this, where it had its own standing in: its
    # succubi-sync runs this script and then succubi-first-wallpaper.
  '';
}
