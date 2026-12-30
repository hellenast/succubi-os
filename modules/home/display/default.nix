# `succubi-display`: the screens' resolution, refresh rate, scale, rotation
# and place, picked on the settings window's Display page
# (home/caelestia-display).
#
#   succubi-display screens    the screens there are, as Hyprland says it (JSON)
#   succubi-display get        what's saved, a line for each screen
#   succubi-display try LINE…  has Hyprland use these, for 15 seconds
#   succubi-display keep       saves the ones being tried
#   succubi-display revert     goes back to what was there before them
#   succubi-display reset      forgets what's saved: the machine's own again
#
# A line is OUTPUT MODE POSITION SCALE TRANSFORM, in Hyprland's words:
#
#   DP-2 2560x1440@165.00 0x0 1 0
#
# A screen that can't show what it's told to stays black, with nobody able
# to click it back. So nothing is saved before it was seen to work, and the
# way back is Hyprland's own timer (display.lua, next to this), which needs
# neither the shell nor the settings window.
#
# The choice is the user's and not the machine's: a file in
# ~/.local/state/succubios, and no deploy is needed. Hyprland's config
# reads it at every (re)load (home/hyprland.nix), after the machine's
# `monitors`, so for the screens in it it's the one that counts. A screen
# that isn't there when others are saved keeps its line for when it's back.
#
# `load` and `trying` are for display.lua. `hyprctl` is the session's, not
# one of this script's own inputs.
#
# A file of its own, not a module, as effects.nix is, for the scripts'
# tests to have it from here too (flake.nix's scriptTools).
{ pkgs }:

pkgs.writeShellApplication {
  name = "succubi-display";
  runtimeInputs = [ pkgs.coreutils pkgs.gawk pkgs.gnugrep ];
  text = ''
    state=''${XDG_STATE_HOME:-$HOME/.local/state}/succubios
    saved=$state/displays
    trying=$state/displays.trying

    die() {
      echo "succubi-display: $*" >&2
      exit 1
    }

    # Only whole lines: Hyprland gets nothing from the file that isn't one.
    line='^[A-Za-z0-9._-]+ [1-9][0-9]*x[1-9][0-9]*@[1-9][0-9]*(\.[0-9]+)? -?[0-9]+x-?[0-9]+ (0\.[0-9]*[1-9][0-9]*|[1-9][0-9]*(\.[0-9]+)?) [0-7]$'
    lines() {
      if [ -r "$1" ]; then grep -E "$line" "$1" || true; fi
    }

    here() { [ -n "''${HYPRLAND_INSTANCE_SIGNATURE-}" ]; }

    # tell COMMAND…: hyprctl, and whether Hyprland took it.
    tell() {
      answer=$(hyprctl "$@" 2>&1) && [ "$answer" = ok ]
    }

    case "''${1-}" in
      screens)
        here || die "there's no Hyprland here to ask."
        hyprctl monitors all -j
        ;;
      get)
        lines "$saved"
        ;;
      load)
        # Hyprland's config starting over ends a trial.
        rm -f "$trying"
        lines "$saved"
        ;;
      trying)
        lines "$trying"
        ;;
      try)
        shift
        [ $# -gt 0 ] || die "nothing to try."
        for wanted; do
          if [[ $wanted == *$'\n'* ]] || ! grep -qE "$line" <<<"$wanted"; then
            die "\"$wanted\" isn't a screen's settings: OUTPUT WIDTHxHEIGHT@RATE XxY SCALE TRANSFORM."
          fi
        done
        here || die "there's no Hyprland here to try it with."
        mkdir -p "$state"
        printf '%s\n' "$@" >"$trying.new"
        mv "$trying.new" "$trying"
        if ! tell eval 'succubi_display.try()'; then
          rm -f "$trying"
          die "Hyprland didn't take it ($answer)."
        fi
        ;;
      keep)
        # Whoever moves the file has it: this, or the timer's revert.
        mv "$trying" "$trying.kept" 2>/dev/null || die "too late: it's back to how it was."
        # The screens that aren't in it keep what they had.
        { lines "$saved" | awk 'NR == FNR { tried[$1] = 1; next } !($1 in tried)' "$trying.kept" -; lines "$trying.kept"; } >"$saved.new"
        mv "$saved.new" "$saved"
        rm -f "$trying.kept"
        tell eval 'succubi_display.keep()' || die "saved, but Hyprland didn't take it ($answer)."
        ;;
      revert)
        # Nothing being tried, nothing to go back from.
        rm "$trying" 2>/dev/null || exit 0
        tell reload || die "Hyprland didn't go back ($answer)."
        ;;
      reset)
        rm -f "$saved" "$trying"
        if ! here; then
          echo "Forgotten. It applies at the next login: there's no Hyprland here to tell." >&2
          exit 0
        fi
        tell reload || die "forgotten, but Hyprland didn't take it ($answer). It applies at the next login."
        ;;
      *)
        echo "usage: succubi-display screens | get | try LINE... | keep | revert | reset" >&2
        exit 64
        ;;
    esac
  '';
}
