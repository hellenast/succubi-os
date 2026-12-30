{ pkgs, lib, ... }:

# Vesktop, a Discord client with Vencord built in, themed by caelestia.
# It's kept out of the dots' communication scratchpad (a
# patched rules.lua in home/hyprland.nix, and the toggle below), so it
# tiles like any other window.
let
  # A second theme, after caelestia's: the system's logo on the DMs button,
  # and the window's buttons as the other windows have them.
  systemTheme = import ./vesktop-theme.nix { inherit pkgs; };
in
{
  home.packages = with pkgs; [
    vesktop
    dart-sass  # the CLI compiles the Discord theme's SCSS with it
  ];

  programs.caelestia.cli.settings = {
    # Writes the theme to ~/.config/vesktop/themes/caelestia.theme.css on
    # every scheme change.
    theme.targets.discord = true;

    # Disabled so Super+D (and anything else using the dots' "communication"
    # toggle) doesn't spawn or move Vesktop onto a special workspace
    # (place_apps() in the dots' functions.lua). Super+D now does nothing.
    toggles.communication.discord = {
      enable = false;
      match = [{ class = "vesktop"; }];
      command = [ "vesktop" ];
      move = true;
    };
  };

  # caelestia writes the theme file, but Vencord only applies the themes
  # listed in its settings' `enabledThemes`, and never adds one because
  # the file exists: without this, Vesktop ran unthemed with no hint why.
  # Merged into Vencord's own settings.json (its settings UI writes
  # there) on every activation, keeping any other theme turned on. The
  # system's theme (above) is copied in, not linked, and listed after
  # caelestia's: Vencord applies them in that order, and the later one
  # wins. Vesktop reads all this at launch: one already running needs a
  # restart.
  home.activation.enableVesktopTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    themes="$HOME/.config/vesktop/themes"
    dest="$HOME/.config/vesktop/settings/settings.json"
    $DRY_RUN_CMD mkdir -p "$themes"
    if [ -z "''${DRY_RUN_CMD:-}" ]; then cat ${systemTheme} > "$themes/succubios-logo.theme.css"; fi
    # That theme under the name it had before: its file goes, and so
    # does its entry in the list below.
    $DRY_RUN_CMD rm -f "$themes/succubishell-logo.theme.css"
    if [ -s "$dest" ]; then
      $DRY_RUN_CMD ${pkgs.jq}/bin/jq '.enabledThemes = ((.enabledThemes // []) - ["caelestia.theme.css", "succubios-logo.theme.css", "succubishell-logo.theme.css"] + ["caelestia.theme.css", "succubios-logo.theme.css"])' "$dest" > "$dest.tmp" \
        && $DRY_RUN_CMD mv "$dest.tmp" "$dest"
    fi
  '';

  # Vesktop saves its window state, including `maximized`, in state.json
  # every time it closes, and asks to be maximized again on launch. On
  # Hyprland that makes it cover the screen instead of tiling. Resetting
  # just that field on every activation keeps it tiled.
  home.activation.unmaximizeVesktop = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    dest="$HOME/.config/vesktop/state.json"
    if [ -e "$dest" ]; then
      $DRY_RUN_CMD ${pkgs.jq}/bin/jq '.maximized = false' "$dest" > "$dest.tmp" \
        && $DRY_RUN_CMD mv "$dest.tmp" "$dest"
    fi
  '';
}
