# `succubi-first-wallpaper`: picks the wallpaper a new install starts on,
# which `caelestia wallpaper` also makes the colour scheme from (the scheme
# a new install starts with is "dynamic-hard", home/caelestia.nix). Every login
# runs it (home/hyprland.nix), and it does nothing once there's a choice of
# the user's.
#
# The wallpaper is the one the machine names: its defaultWallpaper
# (variables.nix), a file in ~/Pictures/Wallpapers. A config repo that
# names one of its own also has to bring it, and that can be long after
# the first login (from a backup, say). Until the file is there `own`
# stands in, SuccubiOS's own in that folder, so the desktop has a
# wallpaper and its colours from the first login instead of the shell's
# fallback picture and no scheme.
#
# The name is read from ~/.config/succubios/default-wallpaper, where
# home/hyprland.nix writes it, and not written into this script: the
# script is then the same on every machine, and an install has it from
# the stick. One per machine would be built at the install, and checked
# as it's built by a linter the stick doesn't hold, so an install with no
# network stopped there. With no such file, the name is `own`.
#
# A mark says it's standing in. With it, the named wallpaper is picked as
# soon as it's found: by the next login, or right after the sync that
# brought it (system/nix.nix's succubi-sync). Another wallpaper chosen
# meanwhile is the user's choice, and the mark goes.
#
# `caelestia` is the session's, not one of this script's own inputs: the
# one the shell runs.
#
# A file of its own, not a module: home/hyprland.nix has it from here,
# and so do the scripts' tests (flake.nix's scriptTools).
{ pkgs, own }:

pkgs.writeShellApplication {
  name = "succubi-first-wallpaper";
  runtimeInputs = [ pkgs.coreutils ];
  text = ''
    dir=$HOME/Pictures/Wallpapers
    own=$dir/${pkgs.lib.escapeShellArg own}
    named=$own
    name=''${XDG_CONFIG_HOME:-$HOME/.config}/succubios/default-wallpaper
    if [ -s "$name" ]; then
      named=$dir/$(cat "$name")
    fi
    state=''${XDG_STATE_HOME:-$HOME/.local/state}
    mark=$state/succubios/wallpaper-stand-in

    chosen=""
    if [ -s "$state/caelestia/wallpaper/path.txt" ]; then
      chosen=$(cat "$state/caelestia/wallpaper/path.txt")
    fi

    if [ -z "$chosen" ]; then
      if [ -e "$named" ]; then
        caelestia wallpaper set "$named"
      elif [ -e "$own" ]; then
        # Marked first: the CLI takes a while after it has written the
        # choice down, and a sync that ends meanwhile looks for the mark.
        # Left behind by a CLI that failed, it does no harm: with no
        # choice written, the next login starts over.
        mkdir -p "$state/succubios"
        : > "$mark"
        caelestia wallpaper set "$own"
      fi
    elif [ -e "$mark" ]; then
      # (The same file, whichever way the CLI wrote its path down.)
      if ! [ "$chosen" -ef "$own" ]; then
        rm -f "$mark"
      elif [ -e "$named" ]; then
        caelestia wallpaper set "$named"
        rm -f "$mark"
      fi
    fi
  '';
}
