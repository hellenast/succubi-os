{ config, lib, pkgs, inputs, ... }:

# Spotify, in the caelestia scheme's colours, which change while it runs.
#
# spicetify patches it while the package is built: Spotify's own colours
# become variables, and the dots' spicetify theme is added. Nothing is
# patched on the machine, so there's nothing to set up after the first
# login, and an update of Spotify (it comes with nixpkgs) can't undo it.
#
# The colours aren't in the package: its caelestia.css is a link to the file
# the CLI renders from the template below on every scheme change, and a
# small script in Spotify's window reads that again every few seconds.
let
  # `colours` is where the rendered template is on the machine.
  themed = colours: pkgs.spotify.overrideAttrs (old: {
    pname = "spotify-caelestia";
    nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.spicetify-cli ];

    postInstall = (old.postInstall or "") + ''
      export HOME=$PWD/spicetify-home SPICETIFY_CONFIG=$PWD/spicetify
      mkdir -p "$HOME" "$SPICETIFY_CONFIG/Themes/caelestia"
      cp --no-preserve=mode ${inputs.caelestia-dots-src}/spicetify/Themes/caelestia/user.css "$SPICETIFY_CONFIG/Themes/caelestia/"
      # Spotify's own colours, for as long as there's no scheme:
      # spicetify fills in whatever a theme doesn't say.
      printf '[caelestia]\ntext = ffffff\n' > "$SPICETIFY_CONFIG/Themes/caelestia/color.ini"
      touch prefs
      chmod -R u+w "$out/share/spotify"
      spicetify config \
        spotify_path "$out/share/spotify" prefs_path "$PWD/prefs" \
        current_theme caelestia color_scheme caelestia \
        check_spicetify_update 0 home_config 0 experimental_features 0
      spicetify backup apply --no-restart

      xpui=$out/share/spotify/Apps/xpui
      # spicetify says nothing when Spotify has moved what it looks for.
      grep -q -- '--background-base:var(--spice-main)' "$xpui"/*.css \
        || { echo "spotify.nix: spicetify didn't find this Spotify's colours" >&2; exit 1; }
      ln -s ${lib.escapeShellArg colours} "$xpui/caelestia.css"
      cp ${liveColours} "$xpui/caelestia.js"
      substituteInPlace "$xpui/index.html" --replace-fail \
        "<link rel='stylesheet' class='userCSS' href='user.css'>" \
        "<link rel='stylesheet' class='userCSS' href='user.css'><link rel='stylesheet' href='caelestia.css'><script defer src='caelestia.js'></script>"
    '';

    # For tests/spotify-theme.nix.
    passthru = (old.passthru or { }) // { withColours = themed; };
  });

  # The file as it is now, in place of the one the page started with. One
  # that's missing or half written is left for the next time. After the body
  # and not in the head: spicetify's own colours are in the body, and the
  # last ones win.
  liveColours = pkgs.writeText "caelestia.js" ''
    (() => {
      const style = document.createElement("style");
      let shown = "";
      const read = async () => {
        try {
          const css = await (await fetch("/caelestia.css", { cache: "no-store" })).text();
          if (css === shown || !css.trimEnd().endsWith("/* end */")) return;
          style.textContent = shown = css;
          document.documentElement.append(style);
        } catch { }
      };
      read();
      setInterval(read, 3000);
    })();
  '';

  # spicetify's colours, as caelestia's own spicetify template picks them
  # from a dark scheme. A light one gets the same: its panels are then a
  # little darker than the window, as in the shell.
  roles = {
    text = "onSurface";
    subtext = "onSurfaceVariant";
    main = "surfaceContainer";
    main-elevated = "surfaceContainerHigh";
    highlight = "primary";
    highlight-elevated = "surfaceContainerHighest";
    sidebar = "surface";
    player = "secondaryContainer";
    card = "surfaceContainerHigh";
    selected-row = "onSurface";
    button = "primary";
    button-active = "primary";
    button-disabled = "outline";
    tab-active = "surfaceContainerHigh";
    notification = "outline";
    notification-error = "error";
    misc = "primary";
  };
in
{
  home.packages = [ (themed "${config.xdg.stateHome}/caelestia/theme/spotify.css") ];

  xdg.configFile."caelestia/templates/spotify.css".text = ''
    :root {
      color-scheme: {{ mode }};
    ${lib.concatStrings (lib.mapAttrsToList (name: colour: ''
      ${"  "}--spice-${name}: #{{ ${colour}.hex }};
      ${"  "}--spice-rgb-${name}: {{ ${colour}.red }},{{ ${colour}.green }},{{ ${colour}.blue }};
    '') roles)}
      --spice-shadow: #000000;
      --spice-rgb-shadow: 0,0,0;
    }

    /* Spotify's green, where spicetify leaves it: a button under the
       pointer, and one held down. */
    .encore-dark-theme .encore-bright-accent-set {
      --background-highlight: color-mix(in srgb, #{{ primary.hex }} 88%, #{{ onSurface.hex }});
      --background-elevated-base: #{{ primary.hex }};
      --background-elevated-highlight: color-mix(in srgb, #{{ primary.hex }} 88%, #{{ onSurface.hex }});
      --background-press: color-mix(in srgb, #{{ primary.hex }} 85%, #{{ surface.hex }});
      --background-elevated-press: color-mix(in srgb, #{{ primary.hex }} 85%, #{{ surface.hex }});
    }
    .encore-dark-theme, .encore-dark-theme .encore-base-set {
      --background-elevated-press: #{{ surfaceContainer.hex }};
    }
    /* end */
  '';

  # Super+M shows and hides Spotify, and starts it when it isn't running.
  # The dots would start it through `spicetify watch`.
  programs.caelestia.cli.settings.toggles.music.spotify = {
    enable = true;
    match = [ { class = "spotify"; } { initialTitle = "Spotify"; } ];
    command = [ "spotify" ];
    move = true;
  };
}
