# `succubi-effects`: the windows' effects, the ones Hyprland draws, picked
# on the settings window's Fun page (home/caelestia-fun/FunPage.qml).
#
#   succubi-effects get                each one and what it's set to, a line each
#   succubi-effects set NAME VALUE     saves it, and has Hyprland use it
#
#   glow         off, inside (the window's edge) or around (the window)
#   border       plain, or gradient: two of the scheme's colours
#   inactive     normal, dimmed or see-through: the windows not in use
#   wobble       off, gentle or jelly: a window bends as it's dragged
#   motion-blur  off or on: windows being moved or resized
#
# The first value of each is what it is with nothing saved. A new install
# starts with a few saved (startingEffects in home/caelestia.nix). The choices are the
# user's and not the machine's settings: each is a file in
# ~/.local/state/succubios/effects, and no deploy is needed. Hyprland's
# config asks for them at every (re)load (home/hyprland.nix's
# hypr-user.lua says what each one is), so `set` has it reload. With game
# mode on, the shell turns them off again after a reload
# (home/caelestia.nix).
#
# `hyprctl` is the session's, not one of this script's own inputs.
#
# A file of its own, not a module: home/hyprland.nix has it from here,
# and so do the scripts' tests (flake.nix's scriptTools). The same on
# every machine, so an install has it from the stick.
{ pkgs }:

pkgs.writeShellApplication {
  name = "succubi-effects";
  runtimeInputs = [ pkgs.coreutils ];
  text = ''
    state=''${XDG_STATE_HOME:-$HOME/.local/state}/succubios/effects
    names=(glow border inactive wobble motion-blur)

    die() {
      echo "succubi-effects: $*" >&2
      exit 1
    }

    # values NAME: what it can be, the one it starts as first.
    values() {
      case "$1" in
        glow) echo "off inside around" ;;
        border) echo "plain gradient" ;;
        inactive) echo "normal dimmed see-through" ;;
        wobble) echo "off gentle jelly" ;;
        motion-blur) echo "off on" ;;
        *) die "there's no effect called \"$1\": ''${names[*]}." ;;
      esac
    }

    # known NAME VALUE
    known() {
      local all
      all=$(values "$1") || exit 1
      [ -n "$2" ] && [[ $2 != *" "* && " $all " == *" $2 "* ]]
    }

    # saved NAME: what's in its file, or what it starts as with no file,
    # or with anything else in it.
    saved() {
      local value="" all
      if [ -r "$state/$1" ]; then read -r value <"$state/$1" || true; fi
      if known "$1" "$value"; then
        echo "$value"
      else
        all=$(values "$1")
        echo "''${all%% *}"
      fi
    }

    case "''${1-}" in
      get)
        for name in "''${names[@]}"; do echo "$name $(saved "$name")"; done
        ;;
      set)
        name=''${2-} value=''${3-}
        known "$name" "$value" || die "$name can be: $(values "$name"). Not \"$value\"."
        # Written whole or not at all, then used at once where there's a
        # Hyprland to tell. Elsewhere (a console, SSH) the next login
        # reads it.
        mkdir -p "$state"
        printf '%s\n' "$value" >"$state/$name.new"
        mv "$state/$name.new" "$state/$name"
        if [ -z "''${HYPRLAND_INSTANCE_SIGNATURE-}" ]; then
          echo "Saved. It applies at the next login: there's no Hyprland here to tell." >&2
          exit 0
        fi
        if ! answer=$(hyprctl reload config-only 2>&1) || [ "$answer" != ok ]; then
          die "saved, but Hyprland didn't take it ($answer). It applies at the next login."
        fi
        ;;
      *)
        echo "usage: succubi-effects get | set NAME VALUE" >&2
        exit 64
        ;;
    esac
  '';
}
