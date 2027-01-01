{ pkgs, lib, ... }:

# Vesktop, a Discord client with Vencord built in, themed by caelestia.
# It's kept out of the dots' communication scratchpad (a
# patched rules.lua in home/hyprland.nix, and the toggle below), so it
# tiles like any other window.
let
  # A second theme, after caelestia's: the system's logo on the DMs button,
  # and the window's buttons as the other windows have them.
  systemTheme = import ./vesktop-theme.nix { inherit pkgs; };

  discordIcon = "${pkgs.papirus-icon-theme}/share/icons/Papirus/64x64/apps/discord.svg";

  # Its tray icon: the character of Discord's logo, without the circle it
  # stands on, and the same with a red dot for unread messages, in place of
  # Vesktop's own two. It's in Discord's blue, which shows on a light bar
  # and on a dark one. The character is the icon's only white path that
  # isn't see-through, and the viewBox is cropped to it.
  trayIcons = pkgs.runCommand "vesktop-tray-icons" { nativeBuildInputs = [ pkgs.librsvg ]; } ''
    mkdir $out
    path=$(grep 'style="fill:#ffffff"' ${discordIcon})
    [ "$(wc -l <<< "$path")" = 1 ]
    draw() {
      echo "<svg xmlns='http://www.w3.org/2000/svg' viewBox='13 13 38 38'>''${path/\#ffffff/#5865f2}$1</svg>" \
        | rsvg-convert -w 64 -h 64 -o "$2"
    }
    draw "" $out/tray
    draw "<circle cx='43.5' cy='20.5' r='7.5' fill='#f00'/>" $out/trayUnread
  '';
in
{
  home.packages = with pkgs; [
    vesktop
    dart-sass  # the CLI compiles the Discord theme's SCSS with it
  ];

  # "Discord" in the launcher, with Discord's own icon: the package's entry
  # with those two lines changed (launcher-entry.nix), in ~/.local/share,
  # which comes before every other place entries are in. Same file name, so
  # whatever starts it by that (the macro pad) still does. Its launchers
  # through the VPN and Tor (network/) are named the same way. The icon is
  # Papirus's, put in hicolor, the theme every program falls back to: the
  # shell doesn't look in Papirus.
  xdg.dataFile."icons/hicolor/scalable/apps/discord.svg".source = discordIcon;
  xdg.dataFile."applications/vesktop.desktop".source = import ./launcher-entry.nix {
    inherit pkgs;
    package = pkgs.vesktop;
    name = "vesktop";
    from = { name = "Vesktop"; icon = "vesktop"; };
    to = { name = "Discord"; icon = "discord"; };
  };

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

  # The tray icons go where Vesktop keeps the ones picked in its settings,
  # as copies, and only when there's none: one picked there stays. The two
  # this put there before, with the logo's circle, are told by their
  # checksums and replaced. Read when Vesktop starts.
  home.activation.vesktopTrayIcons = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    assets="$HOME/.config/vesktop/userAssets"
    $DRY_RUN_CMD mkdir -p "$assets"
    for icon in tray trayUnread; do
      old=
      if [ -e "$assets/$icon" ]; then
        case "$(${pkgs.coreutils}/bin/sha256sum < "$assets/$icon")" in
          043e079961fd97d4fcef48ac949e043680e170f194ad3f3d64271245587362b9* | \
          068f5ecd98a770aeefa95b0d16f4e8275d46375d409e257f129ad9440d2977ea*) old=1 ;;
        esac
      fi
      if [ ! -e "$assets/$icon" ] || [ -n "$old" ]; then
        $DRY_RUN_CMD cp --no-preserve=mode ${trayIcons}/$icon "$assets/$icon"
      fi
    done
  '';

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
