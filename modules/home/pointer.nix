# `succubi-pointer`: whether the pointer speeds up with the mouse
# ("adaptive", libinput's own way: a fast move takes the pointer further
# than a slow one of the same length) or follows it evenly ("flat": the
# same distance at any speed, what most games are played with).
#
#   succubi-pointer get                  which of the two is saved
#   succubi-pointer set flat|adaptive    saves it, and has Hyprland use it
#   succubi-pointer toggle               the other one
#   succubi-pointer touchpads            the touchpads, as Hyprland names them
#
# The choice is the user's and not the machine's settings: it's kept in
# ~/.local/state/succubios/pointer-accel, and no deploy is needed. The
# shell's toggle for it (the utilities panel, home/caelestia.nix) runs
# this, and Hyprland's config reads it at every (re)load
# (succubios_pointer in home/hyprland.nix's hypr-user.lua), which is also
# what `set` has Hyprland run.
#
# Touchpads stay adaptive either way: the choice is about the mouse, and
# a flat touchpad takes several strokes to cross the screen. Hyprland
# can't tell the two apart in its config, so the config asks here, and
# udev knows.
#
# `hyprctl` is the session's, not one of this script's own inputs.
#
# A file of its own, not a module: home/hyprland.nix has it from here,
# and so do the scripts' tests (flake.nix's scriptTools). The same on
# every machine, so an install has it from the stick.
{ pkgs }:

pkgs.writeShellApplication {
  name = "succubi-pointer";
  runtimeInputs = [ pkgs.coreutils pkgs.gawk pkgs.systemd ];
  text = ''
    state=''${XDG_STATE_HOME:-$HOME/.local/state}/succubios/pointer-accel

    die() {
      echo "succubi-pointer: $*" >&2
      exit 1
    }

    # Adaptive unless the file says flat: with no file, or with anything
    # else in it.
    saved() {
      local profile=""
      if [ -r "$state" ]; then read -r profile <"$state" || true; fi
      if [ "$profile" = flat ]; then echo flat; else echo adaptive; fi
    }

    # save PROFILE: written whole or not at all, then used at once where
    # there's a Hyprland to tell. Elsewhere (a console, SSH) the next
    # login reads it.
    save() {
      local answer
      mkdir -p "''${state%/*}"
      printf '%s\n' "$1" >"$state.new"
      mv "$state.new" "$state"
      echo "$1"
      if [ -z "''${HYPRLAND_INSTANCE_SIGNATURE-}" ]; then
        echo "Saved. It applies at the next login: there's no Hyprland here to tell." >&2
        return 0
      fi
      if ! answer=$(hyprctl eval 'succubios_pointer()' 2>&1) || [ "$answer" != ok ]; then
        die "saved, but Hyprland didn't take it ($answer). It applies at the next login."
      fi
    }

    case "''${1-}" in
      get)
        saved
        ;;
      set)
        case "''${2-}" in
          flat | adaptive) save "$2" ;;
          *) die "the pointer is set to flat or adaptive, not \"''${2-}\"." ;;
        esac
        ;;
      toggle)
        if [ "$(saved)" = flat ]; then save adaptive; else save flat; fi
        ;;
      touchpads)
        # udev's list of devices, one paragraph each: the ones it marks as
        # touchpads, by the name Hyprland gives a device (its own, in
        # lower case, with a dash for every space). None where udev
        # can't be asked.
        { udevadm info --export-db 2>/dev/null || true; } | awk '
          BEGIN { RS = ""; FS = "\n" }
          {
            touchpad = 0; name = ""
            for (i = 1; i <= NF; i++) {
              if ($i == "E: ID_INPUT_TOUCHPAD=1") touchpad = 1
              if ($i ~ /^E: NAME="/) name = substr($i, 10, length($i) - 10)
            }
            if (touchpad && name != "") { gsub(/ /, "-", name); print tolower(name) }
          }' | sort -u
        ;;
      *)
        echo "usage: succubi-pointer get | set flat|adaptive | toggle | touchpads" >&2
        exit 64
        ;;
    esac
  '';
}
