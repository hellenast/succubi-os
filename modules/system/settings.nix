{ config, pkgs, inputs, configRoot, hostname, username, userDescription, timeZone, defaultLocale, sshAuthorizedKeys, lowMemory, keyboardLayout, keyboardVariant, keyboardModel, modulesLeftOut, commitSettings, osCheckout, ... }:

# Who uses the machine (user.json: name, time zone, language, the SSH keys
# let in), whether it's a low-end one and which modules it leaves out,
# changed without editing a file by hand:
#
#   succubi-settings                 a menu
#   succubi-settings show            what's saved, and what isn't deployed yet
#   succubi-settings timezone Europe/Lisbon
#   succubi-settings low-end on
#   succubi-settings keyboard us intl
#   succubi-settings module off gaming/steam
#   succubi-settings channel unstable
#
# The shell's settings window (System > This computer and System > Modules,
# home/caelestia.nix) changes the same things through this command, so the
# rules are in one place. Who uses the machine is saved into its own
# hosts/<name>/user.json, which replaces the shared user.json's values on
# this machine only (flake.nix); `--all` saves into the shared one instead.
# The low-end setting, the keyboard and the modules are the machine's own
# lowMemory, keyboardLayout (Variant, Model) and disabledModules, in its hosts/<name>/variables.nix, written the way the
# installer writes them: the command reads the installer's rules for it
# (fresh-install.sh, from the copy of the OS this system was built from).
# The channel, which version of SuccubiOS the updates bring (the Updates
# page's), is the branch the config repo's flake.nix names for it: main,
# the stable one, or dev.
# What's saved is committed in the config repo, unless commitSettings
# (variables.nix) says not to. Nothing changes on the machine until the
# next `deploy`. See docs/machines.md.
let
  # Sets $repo, this repo's folder, and $where, as messages name it.
  repoDir = import ./repo-dir.nix;

  keys = [ "username" "userDescription" "timeZone" "defaultLocale" "sshAuthorizedKeys" ];

  # What this system was built with, for the command to compare what's
  # saved against. `overridden`: the settings this machine's variables.nix
  # sets itself (an empty sshAuthorizedKeys, say), which no user.json
  # can change.
  # (A system with no folder in hosts/, the install stick's live session,
  # has none of its own: installer/live.nix.)
  hostFile = configRoot + "/hosts/${hostname}/variables.nix";
  hostVariables = if builtins.pathExists hostFile then import hostFile else { };
  # The channel, as the lock this system was built with has it. null in the
  # OS's own repo, which is no input of itself.
  lockFile = configRoot + "/flake.lock";
  osInput = if builtins.pathExists lockFile then (builtins.fromJSON (builtins.readFile lockFile)).nodes.succubi-os.original or null else null;
  channel =
    if osInput == null then null
    else { main = "stable"; dev = "unstable"; }.${osInput.ref or "main"} or "other";
  # The checkout this machine is built from instead, if any (system/nix.nix).
  checkout = if pkgs.lib.hasPrefix "~/" osCheckout then "$HOME/${pkgs.lib.removePrefix "~/" osCheckout}" else osCheckout;

  applied = pkgs.writeText "succubios-user.json" (builtins.toJSON {
    inherit username userDescription timeZone defaultLocale sshAuthorizedKeys lowMemory channel;
    keyboard = { layout = keyboardLayout; variant = keyboardVariant; model = keyboardModel; };
    # The modules this system is built without (flake.nix's machineParts).
    disabledModules = modulesLeftOut;
    overridden = builtins.filter (key: hostVariables ? ${key}) keys;
  });

  # What's used where no user.json says: the OS's variables.nix, and the
  # config repo's own over it, if it has one. The command starts from these,
  # since a config repo may have no shared user.json (a new install has the
  # machine's own only) and none has to hold every setting (the installer
  # writes no sshAuthorizedKeys).
  rootFile = configRoot + "/variables.nix";
  defaults = pkgs.writeText "succubios-user-defaults.json" (builtins.toJSON
    (pkgs.lib.getAttrs keys (import ../../variables.nix
      // (if builtins.pathExists rootFile then import rootFile else { }))));

  succubiSettings = pkgs.writeShellApplication {
    name = "succubi-settings";
    runtimeInputs = [ pkgs.jq pkgs.git pkgs.openssh pkgs.gawk pkgs.gnugrep pkgs.gnused pkgs.findutils pkgs.coreutils pkgs.util-linux config.nix.package config.system.build.deployTools.deploy ];
    text = ''
      ${repoDir.find}
      ${repoDir.name}
      host=$(cat /proc/sys/kernel/hostname)
      shared="$repo/user.json"
      own="$repo/hosts/$host/user.json"
      defaults="${defaults}"
      applied="/run/current-system/etc/succubios/user.json"
      # The OS this system was built from: the installer's script, which
      # has the rules for a machine's modules, and what it reads them from.
      os="/run/current-system/etc/succubios/os"
      # Every time zone's name, and glibc's definition of every language
      # it can be built for (one file each: pt_BR, en_US, ...).
      zones_file="${pkgs.tzdata}/share/zoneinfo/tzdata.zi"
      locales_dir="${pkgs.glibc}/share/i18n/locales"
      # Every keyboard layout, variant and model there is.
      xkb_file="${pkgs.xkeyboard_config}/share/X11/xkb/rules/base.lst"

      die() {
        echo "succubi-settings: $*" >&2
        exit 1
      }

      usage() {
        cat <<'EOF'
      Usage: succubi-settings [--all] [COMMAND]

      Who uses this machine. Without a command: a menu.

        show [--json]         what's saved, and what isn't deployed yet
        name NAME             the name shown for the user
        timezone ZONE         as in America/Sao_Paulo
        locale LOCALE         language and formats, as in en_US.UTF-8
        ssh-key add 'KEY'     let a public key log in over SSH
        ssh-key remove N      take out the Nth key `show` lists
        timezones, locales    every value those two take
        low-end on|off        a low-end PC's settings: no animations, blur,
                              shadows or transparency, and memory settings
                              that keep a computer with little RAM responsive
        keyboard LAYOUT [VARIANT [MODEL]]
                              the desktop's keyboard, as in: us intl, or
                              br "" abnt2 (us,br has both to switch between)
        keyboards             every layout, and each one's variants
        modules [--json]      the modules this machine can leave out, and
                              which of them it has
        module on|off NAME    install a module, or leave it out (as in
                              gaming/steam); what it needs follows
        channel [NAME]        which SuccubiOS the updates bring: stable, or
                              unstable (the next version, as it's made)

      Saved for this machine only (the repo's hosts/<name>/user.json, and
      hosts/<name>/variables.nix for the low-end setting, keyboard and modules);
      with --all, who uses it is saved for every machine that has no value
      of its own (its user.json). The channel is the repo's, the same for
      every machine in it (its flake.nix). Nothing changes until the next
      `deploy`.
      EOF
      }

      # installer FUNCTION [ARGS]: one of the installer's functions for an
      # installed machine's settings (fresh-install.sh's settings_*), on
      # this machine's folder in the repo. In a shell of its own: the
      # installer's script brings a few hundred names with it.
      installer() (
        if [ ! -f "$os/fresh-install.sh" ]; then
          die "this system doesn't have the installer's rules yet ($os): run \`deploy\` once, then this again."
        fi
        if [ ! -f "$repo/hosts/$host/variables.nix" ]; then
          die "this machine ($host) has no variables.nix in $where/hosts/$host."
        fi
        # shellcheck source=/dev/null
        source "$os/fresh-install.sh"
        # What it says when it stops, as this command says things.
        # shellcheck disable=SC2329 # the installer's functions call it
        die() {
          echo "succubi-settings: $*" >&2
          exit 1
        }
        # shellcheck disable=SC2034 # the installer's functions read them
        OS_DIR=$(realpath "$os") CONFIG_DIR=$repo HOST=$host WORK=$(mktemp -d)
        trap 'rm -rf "$WORK"' EXIT
        "$@"
      )

      # Whether the installer's rules can be asked: not on a system from
      # before they came with it, nor on a machine with no folder in hosts/.
      has_installer() { [ -f "$os/fresh-install.sh" ] && [ -f "$repo/hosts/$host/variables.nix" ]; }

      zones() { awk '$1 == "Z" { print $2 } $1 == "L" { print $3 }' "$zones_file" | sort -u; }
      # Language_COUNTRY only: the few with a variant after an @ are named
      # differently once built.
      locales() { find "$locales_dir" -maxdepth 1 -type f -printf '%f\n' | grep -xE '[a-z]{2,3}_[A-Z]{2}' | sed 's/$/.UTF-8/' | sort; }

      # merged FILE...: the defaults, with those of the files that exist
      # over them, the last one's values winning.
      merged() {
        local file files=("$defaults")
        for file in "$@"; do
          if [ -f "$file" ]; then files+=("$file"); fi
        done
        jq -s add "''${files[@]}"
      }

      # What's saved for this machine: the shared file, if the repo has
      # one, with the machine's own over it.
      saved() { merged "$shared" "$own"; }

      # The file a change goes to, and the values it starts from.
      target() { if ((all)); then echo "$shared"; else echo "$own"; fi; }
      current() { if ((all)); then merged "$shared"; else saved; fi; }

      # What the system was built with; null before the first deploy that
      # has this command.
      applied() { if [ -f "$applied" ]; then jq . "$applied"; else echo null; fi; }

      # The settings this machine's variables.nix sets itself are out of
      # any user.json's reach.
      writable() {
        if ((!all)) && applied | jq -e --arg key "$1" '(.overridden // []) | index($key)' >/dev/null; then
          die "on this machine, $where/hosts/$host/variables.nix sets $1 itself; change it there (or, for the other machines, with --all)."
        fi
      }

      # commit WHAT FILE...: a setting just saved in FILE, committed in the
      # config repo (commitSettings, variables.nix), so that the system
      # it's deployed to isn't one of "uncommitted changes" for good. What
      # it was saved in only: whatever else is changed or staged there stays so. Under
      # a name of its own when git has none to commit as, as in a repo the
      # installer made. Not in the OS's own repo with the machine in it
      # (from before config repos): that history isn't the user's. The
      # setting is saved whether or not this works.
      commit_settings=${if commitSettings then "1" else "0"}
      commit() {
        local what=$1 as=() said
        shift
        if ((!commit_settings)) || [ ! -e "$repo/.git" ] \
          || ! jq -e '.nodes."succubi-os"' "$repo/flake.lock" >/dev/null 2>&1; then
          return 0
        fi
        if [ -z "$(git -C "$repo" config user.email || true)" ]; then
          as=(-c user.name=SuccubiOS -c user.email=succubios@localhost)
        fi
        if ! said=$({ git -C "$repo" add -- "$@" \
          && { git -C "$repo" diff --cached --quiet -- "$@" \
            || git -C "$repo" "''${as[@]}" commit --quiet -m "Settings: $what" -- "$@"; }; } 2>&1 </dev/null); then
          echo "It couldn't be committed in $where, which changes nothing else: $said" >&2
        fi
      }

      # put KEY JSON-VALUE: the setting, saved. Git is told a new file
      # exists (-N, nothing more), since `deploy` builds what git knows.
      put() {
        local key=$1 value=$2 file tmp
        file=$(target)
        if [ ! -d "''${file%/*}" ]; then die "this machine ($host) has no folder in $where/hosts."; fi
        tmp=$(mktemp "$file.XXXXXX")
        if [ -f "$file" ]; then
          jq --arg key "$key" --argjson value "$value" '.[$key] = $value' "$file" >"$tmp"
        else
          jq -n --arg key "$key" --argjson value "$value" '{ ($key): $value }' >"$tmp"
        fi
        chmod 644 "$tmp"
        mv "$tmp" "$file"
        if [ -e "$repo/.git" ]; then git -C "$repo" add -N -- "$file" 2>/dev/null || true; fi
        case $key in
          userDescription) commit "name" "$file" ;;
          timeZone) commit "time zone" "$file" ;;
          defaultLocale) commit "language" "$file" ;;
          sshAuthorizedKeys) commit "SSH keys" "$file" ;;
        esac
        if ((all)); then
          echo "Saved for every machine that has no value of its own ($where/user.json). Run \`deploy\` to apply it."
        else
          echo "Saved for this machine ($where/hosts/$host/user.json). Run \`deploy\` to apply it."
        fi
      }

      # put_string KEY VALUE WHAT: saved, unless it's already that.
      put_string() {
        if [ "$(current | jq -r --arg key "$1" '.[$key] // ""')" = "$2" ]; then
          echo "$3 is already $2."
          return 0
        fi
        put "$1" "$(jq -n --arg value "$2" '$value')"
      }

      set_name() {
        local name=$1
        writable userDescription
        if [ -z "$name" ]; then die "the name can't be empty."; fi
        if [ "''${#name}" -gt 100 ]; then die "the name can't be longer than 100 characters."; fi
        case $name in
          *:* | *[[:cntrl:]]*) die "the name can't have a colon or a line break in it." ;;
        esac
        put_string userDescription "$name" "The name"
      }

      # suggest LIST WORD: up to 8 of LIST's lines with WORD in them.
      suggest() {
        local near
        near=$(grep -iF -- "$2" <<<"$1" | head -n 8 | paste -sd' ' - || true)
        if [ -n "$near" ]; then echo "Close to it: $near" >&2; fi
      }

      set_timezone() {
        local zone=$1 list
        writable timeZone
        list=$(zones)
        if ! grep -qxF -- "$zone" <<<"$list"; then
          suggest "$list" "$(tr ' ' _ <<<"''${zone##*/}")"
          die "'$zone' isn't a time zone (\`succubi-settings timezones\` lists them)."
        fi
        put_string timeZone "$zone" "The time zone"
      }

      set_locale() {
        local locale=$1 list
        writable defaultLocale
        # "pt_BR" for "pt_BR.UTF-8".
        case $locale in
          *.*) ;;
          *) locale=$locale.UTF-8 ;;
        esac
        list=$(locales)
        if ! grep -qxF -- "$locale" <<<"$list"; then
          suggest "$list" "''${locale%%.*}"
          die "'$1' isn't a language this system has (\`succubi-settings locales\` lists them)."
        fi
        put_string defaultLocale "$locale" "The language"
      }

      add_key() {
        local key=$1 keys
        writable sshAuthorizedKeys
        if ! [[ $key =~ ^(ssh-(ed25519|rsa)|ecdsa-sha2-nistp(256|384|521)|sk-(ssh-ed25519|ecdsa-sha2-nistp256)@openssh\.com)\ [A-Za-z0-9+/=]+(\ [^[:cntrl:]]*)?$ ]] \
          || ! ssh-keygen -l -f - <<<"$key" >/dev/null 2>&1; then
          die "that isn't an SSH public key (one line, as in a .pub file: 'ssh-ed25519 AAAA... name')."
        fi
        keys=$(current | jq '.sshAuthorizedKeys // []')
        # The same key under another name is still the same key.
        if jq -e --arg key "$key" 'any(.[]; split(" ")[0:2] == ($key | split(" ")[0:2]))' <<<"$keys" >/dev/null; then
          echo "That key is already let in."
          return 0
        fi
        put sshAuthorizedKeys "$(jq --arg key "$key" '. + [$key]' <<<"$keys")"
      }

      remove_key() {
        local number=$1 keys count
        writable sshAuthorizedKeys
        keys=$(current | jq '.sshAuthorizedKeys // []')
        count=$(jq length <<<"$keys")
        if ! [[ $number =~ ^[1-9][0-9]*$ ]] || [ "$number" -gt "$count" ]; then
          die "there's no key $number: $count key(s) are let in (\`succubi-settings show\` numbers them)."
        fi
        put sshAuthorizedKeys "$(jq --argjson n "$number" 'del(.[$n - 1])' <<<"$keys")"
      }

      # The machine's own settings as the repo has them, as JSON: whether
      # it's a low-end one, and the modules it leaves out. null where
      # they can't be asked (has_installer).
      machine() {
        local low disabled keyboard
        if ! has_installer; then
          echo null
          return 0
        fi
        # A variables.nix that doesn't evaluate: who uses the machine can
        # still be shown and changed.
        if ! low=$(installer settings_low_end 2>/dev/null) || ! disabled=$(installer settings_disabled 2>/dev/null) \
          || ! keyboard=$(installer settings_keyboard 2>/dev/null); then
          echo null
          return 0
        fi
        jq -n --argjson low "$low" --arg disabled "$disabled" --arg keyboard "$keyboard" \
          '($keyboard | split("\n")) as $names
          | { lowMemory: $low, keyboard: { layout: $names[0], variant: ($names[1] // ""), model: ($names[2] // "") },
              disabledModules: ($disabled | split("\n") | map(select(. != ""))) }'
      }

      # Everything `show` says, as JSON: what the settings window reads.
      # `pending`: saved, and not what the system was built with. The
      # low-end setting and the modules are compared the same way, on a
      # system built since it says what it has of them.
      state() {
        jq -n --arg host "$host" --argjson saved "$(saved)" --argjson applied "$(applied)" --argjson machine "$(machine)" --arg channel "$(channel)" '
          ($applied.overridden // []) as $overridden
          | {
              host: $host,
              saved: $saved,
              applied: (if $applied == null then null else $applied | del(.overridden) end),
              overridden: $overridden,
              lowMemory: (if $machine == null then null else $machine.lowMemory end),
              keyboard: (if $machine == null then null else $machine.keyboard end),
              disabledModules: (if $machine == null then null else $machine.disabledModules end),
              channel: (if $channel == "" then null else $channel end),
              pending: (if $applied == null then [] else
                [ "userDescription", "timeZone", "defaultLocale", "sshAuthorizedKeys"
                  | select(. as $key | ($overridden | index($key) | not) and $saved[$key] != $applied[$key]) ]
                + (if $machine != null and ($applied | has("lowMemory")) and $machine.lowMemory != $applied.lowMemory
                   then [ "lowMemory" ] else [] end)
                + (if $machine != null and ($applied | has("keyboard")) and $machine.keyboard != $applied.keyboard
                   then [ "keyboard" ] else [] end)
                + (if $machine != null and ($applied | has("disabledModules"))
                      and ($machine.disabledModules | unique) != ($applied.disabledModules | unique)
                   then [ "modules" ] else [] end)
                + (if ($channel | IN("stable", "unstable")) and $applied.channel != null and $channel != $applied.channel
                   then [ "channel" ] else [] end)
              end)
            }'
      }

      # --- The channel ---

      # The checkout of the OS this machine is built from, if there is one
      # (osCheckout, variables.nix): no channel then.
      checkout="${checkout}"

      # os_url and os_update: the address the config repo's flake.nix has
      # for SuccubiOS, and its newest commit in flake.lock.
      ${import ./os-update.nix}

      # Which channel that is: stable, unstable, "other" (another branch, a
      # commit, somebody's own copy), "checkout", or nothing where there's
      # no such thing.
      channel() {
        local url
        url=$(os_url "$repo")
        if [ -z "$url" ]; then return 0; fi
        if [ -n "$checkout" ] && [ -e "$checkout/.git" ]; then
          echo checkout
          return 0
        fi
        case $url in
          github:hellenast/succubi-os | github:hellenast/succubi-os/main) echo stable ;;
          github:hellenast/succubi-os/dev) echo unstable ;;
          *) echo other ;;
        esac
      }

      # The branch in flake.nix, and that branch's newest commit in
      # flake.lock: both or neither, so that the repo always builds. The
      # update needs GitHub; without it, everything is put back.
      set_channel() {
        local want=$1 now url kept said lock="''${XDG_STATE_HOME:-$HOME/.local/state}/succubi-updates/deploy.lock"
        case $want in
          stable) url=github:hellenast/succubi-os ;;
          unstable) url=github:hellenast/succubi-os/dev ;;
          *) die "it's \`channel stable\` or \`channel unstable\`." ;;
        esac
        now=$(channel)
        case $now in
          "$want")
            echo "The channel is already $want."
            return 0
            ;;
          "") die "$where has no flake.nix that names a SuccubiOS to follow." ;;
          checkout) die "this machine is built from the SuccubiOS in $checkout, which follows no channel." ;;
          other) die "$where/flake.nix names a SuccubiOS of its own, $(os_url "$repo"); change it there." ;;
        esac
        # A deploy moves the lock too.
        if [ -e "$lock" ] && ! flock -n "$lock" true; then die "a deploy is running; try again when it's done."; fi

        kept=$(mktemp -d)
        cp "$repo/flake.nix" "$repo/flake.lock" "$kept"
        sed -E 's|^([^#]*succubi-os\.url[[:space:]]*=[[:space:]]*")[^"]*"|\1'"$url"'"|' "$kept/flake.nix" >"$repo/flake.nix"
        if ! said=$(os_update "$repo" 2>&1 </dev/null); then
          cat "$kept/flake.nix" >"$repo/flake.nix"
          cat "$kept/flake.lock" >"$repo/flake.lock"
          rm -rf "$kept"
          echo "$said" >&2
          die "couldn't get the $want SuccubiOS from GitHub, so nothing was changed."
        fi
        rm -rf "$kept"
        commit "channel $want" "$repo/flake.nix" "$repo/flake.lock"
        echo "Saved for every machine in this repo ($where/flake.nix). Run \`deploy\` to apply it."
      }

      # --- The low-end setting and the modules ---

      saved_to_variables() { echo "Saved for this machine ($where/hosts/$host/variables.nix). Run \`deploy\` to apply it."; }

      set_low_end() {
        local now
        case $1 in
          on | off) ;;
          *) die "it's \`low-end on\` or \`low-end off\`." ;;
        esac
        now=$(installer settings_low_end)
        if [ "$now" = "$([ "$1" = on ] && echo true || echo false)" ]; then
          echo "The low-end settings are already $1."
          return 0
        fi
        installer settings_low_end "$1"
        commit "low-end PC $1" "$repo/hosts/$host/variables.nix"
        saved_to_variables
      }

      # --- The keyboard ---

      # xkb SECTION: base.lst's lines of one kind (model, layout, variant),
      # as "NAME DESCRIPTION"; a variant's description starts "LAYOUT: ".
      xkb() { awk -v section="$1" '$1 == "!" { on = ($2 == section); next } on && NF { print }' "$xkb_file"; }

      keyboards() {
        { xkb layout; echo; xkb variant; } | awk '
          NF == 0 { variants = 1; next }
          { name = $1; $1 = ""; sub(/^ +/, "") }
          !variants { order[++count] = name; says[name] = $0; next }
          { layout = $1; sub(/:$/, "", layout); sub(/^[^:]*: */, ""); under[layout] = under[layout] "    " name "  " $0 "\n" }
          END { for (i = 1; i <= count; i++) printf "%s  %s\n%s", order[i], says[order[i]], under[order[i]] }'
      }

      # Several layouts to switch between are one value with commas, and
      # so are their variants, in the same order ("us,br" with "intl,").
      set_keyboard() {
        local layout=$1 variant=$2 model=$3 i now
        local -a layouts variants
        if ! [[ $layout =~ ^[A-Za-z0-9_-]+(,[A-Za-z0-9_-]+){0,3}$ ]]; then
          die "'$layout' isn't a keyboard layout, or up to four with commas between them (\`succubi-settings keyboards\` lists them)."
        fi
        IFS=, read -ra layouts <<<"$layout"
        IFS=, read -ra variants <<<"$variant"
        if [ "''${#variants[@]}" -gt "''${#layouts[@]}" ]; then die "there are more variants than layouts."; fi
        for i in "''${!layouts[@]}"; do
          if ! xkb layout | awk -v name="''${layouts[i]}" '$1 == name { found = 1 } END { exit !found }'; then
            suggest "$(xkb layout | awk '{ name = $1; $1 = ""; print name " (" substr($0, 2) ")" }')" "''${layouts[i]}"
            die "'""''${layouts[i]}' isn't a keyboard layout (\`succubi-settings keyboards\` lists them)."
          fi
          if [ -n "''${variants[i]-}" ] \
            && ! xkb variant | awk -v name="''${variants[i]}" -v layout="''${layouts[i]}:" '$1 == name && $2 == layout { found = 1 } END { exit !found }'; then
            die "'""''${variants[i]}' isn't a variant of the layout ''${layouts[i]} (\`succubi-settings keyboards\` lists them)."
          fi
        done
        if [ -n "$model" ] && ! xkb model | awk -v name="$model" '$1 == name { found = 1 } END { exit !found }'; then
          die "'$model' isn't a keyboard model."
        fi
        now=$(installer settings_keyboard)
        if [ "$now" = "$(printf '%s\n' "$layout" "$variant" "$model")" ]; then
          echo "The keyboard is already that."
          return 0
        fi
        installer settings_keyboard "$layout" "$variant" "$model"
        commit "keyboard $layout''${variant:+ $variant}''${model:+ $model}" "$repo/hosts/$host/variables.nix"
        saved_to_variables
      }

      # Every module that can be left out, as JSON: the installer's list
      # (key, group, description, needs, own, on, locked), each with
      # whether the running system has it (`deployed`; null on a system
      # that doesn't say).
      modules_state() {
        local modules
        modules=$(installer settings_modules)
        jq -n --arg host "$host" --argjson modules "$modules" --argjson applied "$(applied)" '
          (if $applied != null and ($applied | has("disabledModules")) then $applied.disabledModules else null end) as $off
          | ($modules | map(. + { deployed: (if $off == null then null else (.key as $key | $off | index($key) | not) end) })) as $all
          | { host: $host, modules: $all, pending: ($all | map(select(.deployed != null and .deployed != .on) | .key)) }'
      }

      show_modules() {
        modules_state | jq -r '
          def name: .key | sub("\\.nix$"; "");
          (.modules | group_by(.group) | map({ group: .[0].group, modules: . })) as $groups
          # The groups in the order the lists have them.
          | (.modules | map(.group) | reduce .[] as $group ([]; if index($group) then . else . + [$group] end)) as $order
          | ($order[] as $group | $groups[] | select(.group == $group)
              | "", .group, (.modules[] | "  [\(if .on then "x" else " " end)] \(name)\(if .deployed != null and .deployed != .on then "  (not deployed yet)" else "" end)\(if .locked != "" and (.on | not) then "  (\(.locked))" else "" end)")),
            "",
            (if .pending | length > 0 then "Not deployed yet: \(.pending | length) of them. Run `deploy` to apply." else "This computer runs what the list says." end)'
      }

      # NAME as the lists have it: "gaming/steam" for "gaming/steam.nix".
      module_key() {
        case $1 in
          *.nix) echo "$1" ;;
          *) echo "$1.nix" ;;
        esac
      }

      # "gaming/vr, gaming/trainers" for those two modules, one a line.
      module_names() {
        local module names=""
        while IFS= read -r module; do names+="''${names:+, }''${module%.nix}"; done <<<"$1"
        echo "$names"
      }

      set_module() {
        local want=$1 module followed modules
        case $want in
          on | off) ;;
          *) die "it's \`module on NAME\` or \`module off NAME\`." ;;
        esac
        module=$(module_key "$2")
        modules=$(installer settings_modules)
        if jq -e --arg key "$module" --argjson on "$([ "$want" = on ] && echo true || echo false)" \
          'any(.[]; .key == $key and .on == $on)' <<<"$modules" >/dev/null; then
          echo "''${module%.nix} is already $want."
          return 0
        fi
        followed=$(installer settings_switch "$module" "$want")
        if [ -n "$followed" ]; then
          if [ "$want" = on ]; then
            echo "Also switched on, as ''${module%.nix} needs it: $(module_names "$followed")"
          else
            echo "Also switched off, as it needs ''${module%.nix}: $(module_names "$followed")"
          fi
        fi
        commit "''${module%.nix} $want" "$repo/hosts/$host/variables.nix"
        saved_to_variables
      }

      show() {
        state | jq -r '
          { userDescription: "Name", timeZone: "Time zone", defaultLocale: "Language", sshAuthorizedKeys: "SSH keys",
            lowMemory: "Low-end PC", keyboard: "Keyboard", modules: "Modules", channel: "Channel" } as $labels
          | . as $state
          # A setting this machine sets itself shows what it uses.
          | def value($key): if $state.overridden | index($key) then $state.applied[$key] else $state.saved[$key] end;
            def note($key): if $state.overridden | index($key) then "  (set in hosts/\($state.host)/variables.nix)" else "" end;
            # A key by its comment ("maria@desktop"), or its start without one.
            def keyname: split(" ") | if length > 2 then .[2:] | join(" ") else "\(.[0]) \(.[1][0:16])..." end;
          "Name        \(value("userDescription"))\(note("userDescription"))",
          "Time zone   \(value("timeZone"))\(note("timeZone"))",
          "Language    \(value("defaultLocale"))\(note("defaultLocale"))",
          "SSH keys    \(value("sshAuthorizedKeys") | if length == 0 then "none (no SSH server)" else to_entries | map("\(.key + 1)) \(.value | keyname)") | join(", ") end)\(note("sshAuthorizedKeys"))",
          "Username    \($state.saved.username)",
          (if $state.lowMemory == null then empty else "Low-end PC  \(if $state.lowMemory then "on" else "off" end)" end),
          (if $state.keyboard == null then empty else
            "Keyboard    \([$state.keyboard | .layout, .variant, .model | select(. != "")] | join(" "))" end),
          (if $state.disabledModules == null then empty else
            "Modules     \($state.disabledModules | if length == 0 then "none left out" else "\(length) left out (`succubi-settings modules` lists them)" end)" end),
          (if $state.channel == null then empty else
            "Channel     \($state | if .channel == "other" then "a SuccubiOS of its own (flake.nix)" elif .channel == "checkout" then "none (built from a checkout)" else .channel end)" end),
          (if $state.pending | length > 0 then "", "Not deployed yet: \($state.pending | map($labels[.]) | join(", ")). Run `deploy` to apply." else empty end)'
      }

      # try COMMAND...: one of the changes above, without leaving the menu
      # when it refuses a value.
      try() { ("$@") || true; }

      menu() {
        local choice value variant model
        while true; do
          echo
          show
          echo
          echo "1) Name   2) Time zone   3) Language   4) Add an SSH key   5) Remove an SSH key"
          echo "6) Low-end PC   7) Modules   8) Channel   9) Keyboard   d) Deploy   q) Quit"
          read -rp "> " choice || break
          case $choice in
            1) if read -rp "Name: " value; then try set_name "$value"; fi ;;
            2) if read -rp "Time zone (as in America/Sao_Paulo): " value; then try set_timezone "$value"; fi ;;
            3) if read -rp "Language (as in en_US.UTF-8): " value; then try set_locale "$value"; fi ;;
            4) if read -rp "Public key (the line in a .pub file): " value; then try add_key "$value"; fi ;;
            5) if read -rp "Remove which key (its number above): " value; then try remove_key "$value"; fi ;;
            6) if read -rp "Low-end PC, for a computer with little memory or slow graphics (on or off): " value; then try set_low_end "$value"; fi ;;
            7)
              try show_modules
              if read -rp "Switch which module (as in gaming/steam; Enter for none): " value && [ -n "$value" ]; then
                if read -rp "On or off: " choice; then try set_module "$choice" "$value"; fi
              fi
              ;;
            8) if read -rp "Channel (stable or unstable): " value; then try set_channel "$value"; fi ;;
            9)
              if read -rp "Layout (as in us or br): " value && read -rp "Variant (as in intl; Enter for none): " variant \
                && read -rp "Model (as in abnt2; Enter for none): " model; then
                try set_keyboard "$value" "$variant" "$model"
              fi
              ;;
            d)
              deploy
              break
              ;;
            q | "") break ;;
            *) echo "Not one of the choices." ;;
          esac
        done
      }

      all=0
      if [ "''${1-}" = --all ]; then
        all=1
        shift
      fi
      # The shared file is optional: without it, the machine's folder is
      # what says this is its repo.
      if [ ! -f "$shared" ] && [ ! -d "$repo/hosts/$host" ]; then
        die "this machine ($host) has no folder in $where/hosts."
      fi
      # Edited by hand, and a comma went missing.
      for file in "$shared" "$own"; do
        if [ -f "$file" ] && ! jq -e 'type == "object"' "$file" >/dev/null 2>&1; then
          die "$file isn't JSON as user.json has it ({ \"timeZone\": \"...\", ... }); fix it, or delete it if it's the machine's own."
        fi
      done

      case "''${1-}" in
        "") menu ;;
        -h | --help) usage ;;
        show)
          if [ "''${2-}" = --json ]; then state; else show; fi
          ;;
        timezones) zones ;;
        locales) locales ;;
        name | timezone | locale)
          if [ $# -ne 2 ]; then die "$1 takes one value (in quotes if it has spaces)."; fi
          case $1 in
            name) set_name "$2" ;;
            timezone) set_timezone "$2" ;;
            locale) set_locale "$2" ;;
          esac
          ;;
        ssh-key)
          case "''${2-} $#" in
            "add 3") add_key "$3" ;;
            "remove 3") remove_key "$3" ;;
            *) die "it's \`ssh-key add 'KEY'\` or \`ssh-key remove N\`." ;;
          esac
          ;;
        low-end)
          if [ $# -ne 2 ]; then die "it's \`low-end on\` or \`low-end off\`."; fi
          set_low_end "$2"
          ;;
        keyboard)
          if [ $# -lt 2 ] || [ $# -gt 4 ]; then die "it's \`keyboard LAYOUT [VARIANT [MODEL]]\`."; fi
          set_keyboard "$2" "''${3-}" "''${4-}"
          ;;
        keyboards) keyboards ;;
        modules)
          if [ "''${2-}" = --json ]; then modules_state; else show_modules; fi
          ;;
        module)
          if [ $# -ne 3 ]; then die "it's \`module on NAME\` or \`module off NAME\`."; fi
          set_module "$2" "$3"
          ;;
        channel)
          case $# in
            1) channel ;;
            2) set_channel "$2" ;;
            *) die "it's \`channel stable\` or \`channel unstable\`." ;;
          esac
          ;;
        username)
          die "the username is chosen when installing: the home folder and everything in it carry it, so it isn't changed afterwards."
          ;;
        *)
          usage >&2
          exit 2
          ;;
      esac
    '';
  };
in
{
  environment.etc."succubios/user.json".source = applied;
  # The OS this system was built from, for the installer's rules
  # (succubi-settings, above).
  environment.etc."succubios/os".source = inputs.self.outPath;
  environment.systemPackages = [ succubiSettings ];

  # For its tests to get at (tests/scripts.nix).
  system.build.succubiSettings = succubiSettings;
}
