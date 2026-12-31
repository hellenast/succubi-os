# Sourced after fresh-install.sh by the module tests (fresh-install-modules.bats),
# where there's no nix to ask: host_eval answers the question
# load_modules has, the machine's disabledModules, by reading the list
# from its variables.nix, and the ones about lowMemory and the keyboard
# by their lines there.
# Anything else fails, as a variables.nix that doesn't evaluate would.
host_eval() {
    case $1 in
        *v.lowMemory*)
            if grep -qE '^[[:space:]]*lowMemory = true;' "$(host_file)"; then printf true; else printf false; fi
            ;;
        *v.disabledModules*)
            awk '/^[[:space:]]*disabledModules = \[/ { on = 1 } on { print } on && /\];/ { exit }' "$(host_file)" |
                sed 's/#.*//' | grep -oE '"[^"]+"' | tr -d '"' || true
            ;;
        v.keyboardLayout | v.keyboardVariant | v.keyboardModel)
            sed -nE "s/^[[:space:]]*${1#v.} = \"(.*)\";.*/\\1/p" "$(host_file)" | tr -d '\n'
            ;;
        *) return 1 ;;
    esac
}

# The modules switched on, or off, one per line, in the catalog's order.
modules_on() { modules_at 1; }
modules_off() { modules_at 0; }
modules_at() {
    local module
    for module in "${MOD_KEYS[@]}"; do
        if [[ ${MOD_ON[$module]} == "$1" ]]; then printf '%s\n' "$module"; fi
    done
}
