# `succubi-windows`: how windows are laid out, picked in the settings
# window (Wallpaper & style, "Overlapping windows").
#
#   succubi-windows get           tiles or floating
#   succubi-windows set LAYOUT    saves it, and has Hyprland use it
#
#   tiles     windows share the screen: what a new install has
#   floating  they lie over each other, as on Windows: a title bar with
#             minimise, maximise and close, and Alt+Tab between them
#
# The choice is the user's and not the machine's: a file in
# ~/.local/state/succubios, and no deploy is needed. Hyprland's config
# asks for it at every (re)load (home/hyprland.nix), and what it does then
# is in windows.lua, next to this.
#
# GTK apps that draw their own title bar (Zen, GNOME's) take its buttons
# from a setting of GNOME's, which starts as nothing but close: all three
# with floating windows, and as it was with tiles.
#
# `hyprctl` is the session's, not one of this script's own inputs.
#
# A file of its own, not a module, as effects.nix is, for the scripts'
# tests to have it from here too (flake.nix's scriptTools).
#
# `titleBars` is the title bars' plugin (hyprbars), with a patch that has it
# say when a window starts being dragged, by whatever, and which: Hyprland's
# config has no event for it, and dragging one to the side of the screen is
# how it gets half of it. The patch also has X11 apps that draw their own
# title bar (Steam) be dragged by it, which Hyprland leaves undone.
{ pkgs }:

{
titleBars = pkgs.hyprlandPlugins.hyprbars.overrideAttrs (old: {
  patches = (old.patches or [ ]) ++ [ ./hyprbars-drag.patch ];
});

command = pkgs.writeShellApplication {
  name = "succubi-windows";
  runtimeInputs = [ pkgs.coreutils pkgs.dconf ];
  text = ''
    state=''${XDG_STATE_HOME:-$HOME/.local/state}/succubios
    buttons=/org/gnome/desktop/wm/preferences/button-layout

    die() {
      echo "succubi-windows: $*" >&2
      exit 1
    }

    case "''${1-}" in
      get)
        value=""
        if [ -r "$state/windows" ]; then read -r value <"$state/windows" || true; fi
        if [ "$value" = floating ]; then echo floating; else echo tiles; fi
        ;;
      set)
        value=''${2-}
        case "$value" in
          floating) dconf write "$buttons" "':minimize,maximize,close'" || true ;;
          tiles) dconf reset "$buttons" || true ;;
          *) die "windows can be: tiles floating. Not \"$value\"." ;;
        esac
        # Written whole or not at all, then used at once where there's a
        # Hyprland to tell. Elsewhere (a console, SSH) the next login
        # reads it.
        mkdir -p "$state"
        printf '%s\n' "$value" >"$state/windows.new"
        mv "$state/windows.new" "$state/windows"
        if [ -z "''${HYPRLAND_INSTANCE_SIGNATURE-}" ]; then
          echo "Saved. It applies at the next login: there's no Hyprland here to tell." >&2
          exit 0
        fi
        if ! answer=$(hyprctl reload config-only 2>&1) || [ "$answer" != ok ]; then
          die "saved, but Hyprland didn't take it ($answer). It applies at the next login."
        fi
        ;;
      *)
        echo "usage: succubi-windows get | set tiles|floating" >&2
        exit 64
        ;;
    esac
  '';
};
}
