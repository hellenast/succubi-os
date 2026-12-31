# Caelestia theming

caelestia-cli re-themes the desktop on every wallpaper/scheme change. Most of that is automatic (GTK/Qt, terminal, Hyprland, btop, fuzzel, Papirus folders). The apps below are integrated by this repo and each has something to know or do once.

How the integrations plug in (`modules/home/caelestia.nix`):
- **User templates** — files in `~/.config/caelestia/templates` with `{{ colour.hex }}`-style placeholders, rendered into `~/.local/state/caelestia/theme/` on every scheme change *and* on every home-manager activation (so a fresh deploy has colours without waiting for a wallpaper change).
- **`caelestia.postHooks`** — commands run in the background after every scheme change.

## The Fun page (`home/caelestia-fun/`)

The shell's settings window has a **Fun** page for the looks that do nothing but look good. A change shows at once and stays, with no deploy, and each user of a machine has their own.

- **Desktop**: a clock on the wallpaper (its place, its size, a frosted panel behind it) and bars that move with the music (hidden behind windows or not).
- **Wallpaper**: how one wallpaper turns into the next, from the shell's 27 transitions. A wallpaper that moves is a video picked in Wallpaper & style.
- **Windows**: a glow on the window in use (inside its edge, or around it), a border in two of the scheme's colours, the windows not in use dimmed or see-through, wobbly windows that bend as they're dragged, and motion blur.
- **Shell**: how much the panels wobble as they open, a message with the song's name whenever it changes, and the wallpaper on the lock screen in place of a blurred picture of the open windows.
- A new install starts with a small clock at the top right with its frosted panel, the music bars (hidden behind windows), the Crosswarp transition, the gradient border, the gentle wobble and the wallpaper on the lock screen (`caelestiaShellSettings` and `startingEffects` in `modules/home/caelestia.nix`). The rest is off, and the panels' stretch is the normal one. Only a new install does: a machine that has its settings already keeps them.
- The shell's own are saved with its other settings, in `~/.config/caelestia/shell.json`. The windows' are Hyprland's: `succubi-effects` (`home/effects.nix`) keeps them in `~/.local/state/succubios/effects` and has Hyprland read its config again. In a terminal, `succubi-effects get` lists them and `succubi-effects set glow around` changes one.
- Game mode holds all of it off until it's over, and leaves what's picked as it is ([gaming.md](gaming.md#the-shells-game-mode-homecaelestianix)). On a machine with `lowMemory`, where game mode is always on, the page is greyed out in the list and can't be opened.

## Overlapping windows (`home/windows/`)

Windows that behave as on Windows, in place of tiles that share the screen: **Overlapping windows**, last in the settings window's Wallpaper & style. It's off on a new install, takes effect at once with no deploy, and each user has their own. On a low-end PC and in game mode it works the same.

- **Every window floats** over the others and has a title bar, in the scheme's colours, with minimise, maximise and close at the right. Drag it by the bar, resize it from any edge; a double click on the bar maximises. The window in use is the one clicked last, not the one under the pointer.
- **Maximised**, a window fills the screen up to the shell's bar, and others can still lie over it. The button again puts it back.
- **Minimised**, it's an icon under the bar's workspaces; a click brings it back.
- **Alt+Tab** goes through the workspace's windows, the last used first and the minimised ones too: hold Alt, Tab to the one you want, let go. Shift goes the other way.
- **Dragged to a side of the screen**, corners included, a window gets that half; to the very top, it's maximised. An outline shows where it would go before you let go. Dragged away from there, it has its own size again.
- **Super** and an arrow: left or right for half the screen, up to maximise, down to put it back and then to minimise. **Alt+F4** closes. (With tiles, Super and an arrow goes to the next window, as always.)
- An app that draws its own title bar gets no second one. The ones known to are listed in `home/windows/windows.lua` (`own_bar`): an app with two bars goes there. GTK's own get all three buttons.
- In a terminal: `succubi-windows get`, and `succubi-windows set floating` or `set tiles`. Back to tiles, minimised windows return and those that were floated are tiles again.
- The title bars are a Hyprland plugin (hyprbars, with a patch of ours that has it say when a window is being dragged), which runs inside Hyprland. It's loaded the first time this is on, and stays until the next login: back to tiles it's only turned off, and an update of it waits for the next login too. Taking it out of a running Hyprland crashes it.

## The Display page (`home/display/`)

**Display**, in the settings window, has each screen's resolution, refresh rate, scale and rotation. With more than one, a map shows how they stand: drag a screen to where it is on the desk, click one to change it.

- **Apply** makes the changes together and asks whether to keep them. With no answer in 15 seconds they're undone, by Hyprland itself: a screen that went black comes back on its own.
- Screens always end up touching each other and never overlapping, since the pointer only crosses where they touch. When one changes size, those to its right and under it move along.
- The scales offered are the ones that leave whole pixels at that resolution, nearest to 100%, 125%, 150% and so on. Hyprland takes no others.
- What's kept needs no deploy, and each user of a machine has their own, in `~/.local/state/succubios/displays`. It comes before the machine's `monitors` ([machines.md](machines.md#the-machines-variables)), for the screens in it. **Back to this computer's own** forgets it.
- It goes by the connector (`DP-2`): another screen plugged in to the same one gets the same settings, or its nearest mode when it doesn't have that one.
- In a terminal: `succubi-display get` lists what's kept, `succubi-display try "DP-2 2560x1440@165.00 0x0 1 0"` tries it (then `keep` or `revert`), and `succubi-display reset` forgets it all.

## Wallpapers

The shell's wallpaper picker shows what's in `~/Pictures/Wallpapers`, images and videos alike, and the colour scheme is made from the one picked.

- **A new install starts on SuccubiOS's own**, `succubios.png`: the logo on a dark gradient, put in that folder by `home/hyprland.nix`. So it has a wallpaper and a colour scheme from the first login.
- **The scheme it starts with is "dynamic-hard"**: made from the wallpaper, on near-black surfaces, so its colours are that wallpaper's from the first login and follow every wallpaper picked after it. The CLI's own default is "caelestia", whatever the wallpaper is; `home/caelestia.nix` changes that default. Another scheme chosen in the shell's settings stays chosen.
- **Your own** go in `~/Pictures/Wallpapers`, by hand or any way you like. Nothing else is needed for the picker to show them.
- **`defaultWallpaper`**, in the config repo's `variables.nix`, names the file in that folder a machine starts on. A machine whose file isn't there yet (it comes with a sync or a backup, after the first login) starts on the OS's own, colours included, and moves to yours as soon as it's found: right after the sync that brings it, or at the next login. Another wallpaper picked in the meantime stays. Once a wallpaper has been chosen, that's left alone.
- **The same wallpapers on every machine** is what `succubios.sync` is for: a module in the config repo names a program that brings the folder from wherever it's kept (a cloud drive, a NAS), and then every `deploy` runs it, the bar's update icon counts the files waiting along with the commits, and its Deploy button brings them down even with no commit to deploy ([getting-started.md](getting-started.md#modules-secrets-and-inputs-of-your-own), [deploying.md](deploying.md#whats-not-deployed-yet)). The OS brings no such program of its own.

## Shell GIFs (`home/caelestia.nix`)

The power menu's GIF (`session.gif`, in place of the shell's spinning girl) and the media player's GIF (`media.gif`, in place of its cat) live in the repo under `modules/home/caelestia-gifs/`. Home-manager links them to `~/.local/share/caelestia/gifs/` and points `~/.config/caelestia/shell.json` at them on every activation (with speeds `sessionGifSpeed = 1` and `mediaGifSpeedAdjustment = 120`, matching a 1-second 2-beat loop at 120 BPM). A GIF chosen in the shell's own settings is left alone.

## delta (`home/terminal.nix`)

- Diffs (`git diff`, `git show`, `git log -p`, and lazygit's) take their colours from the scheme: removed and added lines are the scheme's error and success colours faded into its background, and the code's own highlighting uses the terminal's colours, which caelestia already sets. The colours are written to `~/.local/state/caelestia/delta.gitconfig` on every scheme change and every deploy, and git includes that file.

## Spotify (`home/apps/spotify.nix`)

- Nothing to set up: spicetify patches Spotify while the package is built, so it's themed from its first start, and an update can't undo it.
- Live: a new scheme shows in a running Spotify within a few seconds, light and dark included. The colours are the `spotify.css` template, which Spotify's window reads again every three seconds.
- The page to log in on keeps Spotify's own colours: spicetify doesn't patch it.
- Spotify's version is the one in nixpkgs, and moves with it. One that spicetify can't patch yet makes the rebuild fail, or the test (`tests/spotify-theme.nix`), rather than leave Spotify unthemed.
- The Flatpak this was before isn't removed by a deploy, nor is its login carried over. If it's still there: `flatpak uninstall --user --delete-data com.spotify.Client`.

## Spotube (`home/apps/spotube.nix`)

- Millennium, Spotube 6's built-in theme, has no custom colours (three fixed palettes), so the scheme's colours are patched into a copy of its binary in `~/.cache/caelestia/spotube`, and the `spotube` command runs that. On btrfs the copy is a reflink and takes next to no space. Delete the directory to drop it; the next launch makes it again.
- Not live: the copy is redone at launch when the scheme has changed, so a new scheme shows the next time Spotube starts. Light/dark does follow live (the theme mode is kept on "System"), but a switch while Spotube runs shows Spotube's stock palette for the new mode until it restarts.
- In light mode a few things stay plain white (raised buttons and cards): Spotube shares that white with the rest of the app, so it can't be patched on its own.
- The palette and theme mode are set in Spotube's settings at launch, so changing them there only lasts until the next launch. The very first start is on the default palette, where text on the accent stays white.
- Spotube 6.1 added installable themes (Settings > Appearance). The scheme's colours only show on Millennium, the built-in one: with another theme selected, Spotube looks the way that theme says.
- A Spotube update that moves the colours makes the rebuild fail at `spotube-palettes.json`, rather than silently leaving Spotube unthemed. Its colour table comes from millennium's `theme/Theme.kt` and needs updating with it.
- Packaged in the module itself until nixpkgs moves past 5.x; a rebuild warns once it has.
- Spotube 6 doesn't carry anything over from 5: it starts over in `~/.local/share/Spotube` (plugins are a new kind too, so the Spotify one needs installing and logging into again). 5's data is left behind in `~/.local/share/oss.krtirtho.spotube`.

## Vesktop (`home/apps/vesktop.nix`)

- caelestia writes `~/.config/vesktop/themes/caelestia.theme.css` on every scheme change. Vencord never enables a theme just because it exists, so every deploy adds it to Vencord's enabled themes (`enabledThemes` in `~/.config/vesktop/settings/settings.json`); a Vesktop that was already open needs a restart the first time.
- The DMs button shows the system's logo instead of caelestia's: a second theme, `succubios-logo.theme.css`, written and enabled by the same step, after caelestia's.
- That second theme also has the window's buttons look as on every other window's title bar. Midnight makes three coloured dots of them.
- And it keeps the statuses (online, idle, do not disturb, streaming, offline) in Discord's own colours, which would otherwise follow the scheme.
- The theme (Midnight) loads its base styles from `refact0r.github.io` when Vesktop starts: offline, only the colours apply.

## VSCodium (`home/apps/vscodium.nix`)

- The dots' theme extension is installed once from its `.vsix` and then left alone, so it can keep regenerating its own theme file. To move to a new extension version, delete `~/.vscode-oss/extensions/soramanew.caelestia-vscode-integration-*` so it reinstalls.
- That's the only extension the OS installs. Extensions added from the Extensions panel stay on that machine; to have some on every machine, a home module in the config repo ([getting-started.md](getting-started.md#modules-secrets-and-inputs-of-your-own)) lists them. They're installed the same way, only when missing, and VSCodium keeps them up to date itself afterwards. Each has to be in nixpkgs' `vscode-extensions`:

  ```nix
  # modules/home/apps/vscodium.nix in your config repo, listed in its modules/home/default.nix
  { pkgs, ... }:
  {
    succubios.vscodium = {
      extensions = with pkgs.vscode-extensions; [ jnoortheen.nix-ide eamodio.gitlens ];
      # Settings of your own, over the ones that come with the theme.
      settings."editor.formatOnSave" = true;
      # Ones taken off the list, uninstalled from machines that have them.
      removedExtensions = [ ];
    };
  }
  ```

## Zen (`home/apps/zen.nix`)

- Colours come from CaelestiaZen, a community Sine mod that reads the scheme straight from `~/.local/state/caelestia/scheme.json` — not caelestia's CaelestiaFox extension, which is Firefox-only (upstream marks Zen theming won't-fix). If CaelestiaFox is installed in Zen, it does nothing and can be removed.
- Since 2.0 the mod also restyles Zen's interface (M3 Expressive: pill tabs, floating URL bar, FAB menu, ...). Its Sine settings switch that back to Zen's default look, or change shape and density. Website tinting is off (`caelestia.zen.tint` in `zen.nix`), so only the browser UI is themed.
- After the first deploy, restart Zen once: Sine's loader is part of the Zen package, so an already-running Zen doesn't have it. From then on it follows every scheme change live. After a CaelestiaZen bump, if the new version's look doesn't show up, `about:support` → **Clear Startup Cache** and restart.
- Light/dark follows the scheme: the mod switches Zen, and the light/dark preference websites see, whenever caelestia's mode changes. Turning off **Follow Caelestia light/dark** in its settings hands that back to Zen's own setting (Settings > Look and Feel).
- `profiles.ini` is Nix-managed, so `zenProfilePath` has to match the profile directory Zen actually uses; a mismatch opens a new empty profile (the old one stays on disk).
- Sine and the mod don't self-update (disabled on purpose — their files are Nix-managed). Sine moves with the zen-browser flake input; CaelestiaZen is pinned by rev/hash and bumped by hand.
- The extensions it starts with, and uBlock Origin's filter lists, are the same as Helium's: [Browser extensions](#browser-extensions-homeappsbrowser-extensionsnix), below.
- A new install starts with no spaces and no essentials of the OS's: the browser is as Zen ships it, apart from the theme and the extensions. A config repo's `variables.nix` can list its own in `zenSpaces` (`variables.nix` here has an example), with the essentials of each; each space gets a container of the same name, so each keeps its own cookies and logins. Taking a space off the list, or the whole list away, removes nothing from a profile that already has it. `zen-spaces.py`, next to `zen.nix`, writes the listed ones into the profile when Zen isn't running: at boot, and every time Zen is started. So after a rebuild with Zen open, a change to the list shows once Zen is closed and opened again. On a new install of a machine that lists some, they're there before Zen's first start. On a machine whose spaces were made by hand, the first time takes the first space there as the first on the list, the second as the second and so on, whatever they were called, each keeping its tabs, its container and its logins; after that, reordering them in Zen changes nothing. A space on the list gets its name, icon and container's colour set back, and keeps whatever background it was given in Zen. An essential on the list that's missing from its space is added, and comes back if removed in Zen; one already pinned by hand on that site is kept as it is, so a different address for the same site there doesn't make a second one. Spaces, essentials and tabs made in Zen are left alone, but only exist on that machine; to have one everywhere, add it to the list (`uuidgen` for a new space's `id`). Only addresses are declared, not logins: after a fresh install each essential opens on its site's sign-in page.

## Helium (`home/apps/helium.nix`)

- A Chrome theme generated from the scheme, loaded unpacked on every start, so Helium gets caelestia's exact surface colours. (Not caelestia's own Chromium approach, the `BrowserThemeColor` policy: Chrome clamps policy themes to a mid-tone frame no matter how dark the seed.)
- Not live: Chrome reads themes only at startup, so a scheme change shows on Helium's next start. Accents (focus rings, buttons) stay Chrome's blue — themes have no slot for them.
- The first start after deploying shows an "Installed theme Caelestia" bar once; don't click Undo. Any policy that sets a theme colour would block this theme ("blocked by the administrator"), which is why caelestia's `theme.targets.chromium` is off.

## Browser extensions (`home/apps/browser-extensions.nix`)

Zen and Helium start with the same extensions: uBlock Origin, Violentmonkey, Video DownloadHelper, Enhancer for YouTube, ImprovedTube, Return YouTube Dislike and Augmented Steam, plus BTRoblox on a machine with Roblox (`gaming/roblox.nix`).

- **Zen** installs the missing ones from addons.mozilla.org on its next start after a deploy, and updates them itself from then on. In `about:addons` they can be switched off but not removed while they're on the list.
- **Helium** installs them from the Chrome Web Store, and only once its first-run screen has been answered with its services left on: Helium fetches extensions through its own proxy, which that screen switches on, and without it nothing is installed. The first ones are there within a minute or two of that start, the rest by the next. In `helium://extensions` they can be switched off but not removed while they're on the list. uBlock Origin isn't installed there: Helium comes with it built in.
- **uBlock Origin's filter lists** are set in both: its own defaults, plus AdGuard's ad, tracking, social, cookie-notice and annoyance lists, EasyList's annoyance lists, and the phishing and malware ones. The selection is put back at every start of the browser, so a list switched on or off in uBlock's dashboard is as it was after a restart. Filters of your own ("My filters") are kept.
- Only the extensions are declared, not their settings or sign-ins. Those are in the profile (`~/.config/zen`, `~/.config/net.imput.helium`).

To add an extension or a list on every machine, a home module in the config repo ([getting-started.md](getting-started.md#modules-secrets-and-inputs-of-your-own)) adds to the two settings. An extension has an entry per browser it's for; one alone is fine:

```nix
# modules/home/apps/browsers.nix in your config repo, listed in its modules/home/default.nix
{
  succubios.browser.extensions.dark-reader = {
    # Zen: the ID from about:support (Add-ons) once it's installed by hand,
    # and the last part of its addons.mozilla.org address.
    firefox = { id = "addon@darkreader.org"; slug = "darkreader"; };
    # Helium: the last part of its Chrome Web Store address.
    chromium = "eimadpbcbfnmbkopoojfekhnkhdbieeh";
  };

  # By the name uBlock's own list of lists gives it (assets.json in its
  # repository); a list from elsewhere goes by its address.
  succubios.browser.ublockLists = [ "spa-1" ];
}
```

To take one of the OS's away on your machines: `succubios.browser.extensions.augmented-steam = lib.mkForce { };` (the names are in `browser-extensions.nix`).

## ZapZap (`home/apps/zapzap.nix`)

- WhatsApp Web: the `zapzap.css` template, linked into ZapZap's global customizations folder (`~/.local/share/ZapZap/customizations/global/css/caelestia.css`) and switched on in `ZapZap.conf` on every activation. It overrides WhatsApp's `--WDS-*` colour variables (list from Catppuccin's WhatsApp Web userstyle, mapped onto caelestia's Material roles).
- ZapZap's own window (menu bar, dialogs): ZapZap hardcodes its Qt palette, so the package is patched to overlay it with the rendered `zapzap-qt.json`. That means it builds locally instead of coming from the binary cache.
- Not live: both are read when ZapZap starts (the CSS also on a page reload, Ctrl+R). The logged-out QR/landing page keeps WhatsApp's cream background — it's hardcoded there, not a variable.
- Removing `caelestia.css` in ZapZap's Customizations settings only lasts until the next rebuild re-links it; disabling it there (the per-file toggle) sticks.

## Beeper (`home/apps/beeper.nix`)

- Beeper's own custom CSS feature: the `beeper.css` template, copied to `~/.config/BeeperTexts/custom.css` on every scheme change and every deploy. A copy and not a link, because since 4.3.418 Beeper refuses to read a file that's really somewhere else (`beeper-css.nix`). Nothing to switch on — Beeper loads that file whenever it exists. It maps caelestia's Material roles onto Beeper's colour variables (and fixes the few places Beeper hardcodes white text on the accent).
- Not live: Beeper reads the file at startup, and on **Reload custom CSS** in its command bar (or **Reload CSS** next to the custom CSS settings). Light/dark does follow the desktop live, as long as Beeper's theme stays on **System** (its default).
- Leave Beeper's colour themes (the monochrome and gradient ones in its appearance settings) on the default: they paint their own tints and gradients over the scheme.
- Beeper's **Open CSS file in editor** edits that copy, which the next scheme change or deploy overwrites; changes belong in the template in `beeper.nix`. **Reset CSS** deletes it, so Beeper runs unthemed until the next scheme change or deploy puts it back.
- The onboarding and login screens' illustrations are images and keep their own colours.

## qBittorrent (`home/apps/qbittorrent.nix`)

- Nothing to do by hand. It's themed by caelestia's Qt theming: the CLI writes the colours and a config to `~/.config/qtengine/` on every scheme change, and the dots set `QT_QPA_PLATFORMTHEME=qtengine`.
- That only does something for an app that can load the qtengine plugin and the Darkly style the config names. Neither is installed desktop-wide, so the module puts both on qBittorrent's own plugin path, and other Qt apps are left as they were.
- Not live: restart qBittorrent to see a new scheme.
- The toolbar shows icons only. qtengine's own default makes toolbar labels overlap, so the module's copy is patched; right-click the toolbar to pick another style.

## Steam (`gaming/steam.nix`)

- Millennium (Steam client modding) plus the Material theme with its Matugen colour option, fed by the `steam-material.css` template. Colours and light/dark follow scheme changes live — the theme re-reads its colour file every 1.5s.
- First launch after deploying: Millennium may show its welcome dialog once. The active theme and colour option are set in `~/.config/millennium/config.json` on every activation, so picking another theme in Millennium only lasts until the next rebuild.
- Millennium hooks in by symlinking `~/.local/share/Steam/steamrt64/libXtst.so.6` (and `ubuntu12_64/libXtst.so.6`, for Steam's older client) on every Steam launch. If it's ever removed from `gaming/steam.nix`, delete those two symlinks by hand, or Steam keeps trying to load a library that's gone.
- Millennium and the theme are pinned (the `millennium-package` input's URL in `flake.nix`; rev + hash in `gaming/steam.nix`) with their in-app update checks off — bump them there. Millennium (v3.8.0) is built from nixpkgs' recipe at a fixed nixpkgs commit, against this system's nixpkgs.
- Steam updates itself, whatever is pinned here, and a Steam update can leave Millennium behind: Steam then looks stock in its main window (the store and community pages may still be themed), and `~/.local/share/Steam/logs/webhelper_js.txt` has a `SteamUI: ERROR` right after "Loading Millennium Software Development Kit". The fix is a newer Millennium: put the nixpkgs commit that has it in the `millennium-package` URL, `nix flake update millennium-package`, deploy, restart Steam. Steam's update of 20 December 2026 did this to Millennium 3.6.3.
- A Steam update can rename its client's CSS classes. The theme uses the old names and Millennium translates them from its own table, which misses some: that part of Steam then stays stock while the rest is themed. The missing ones go in `steamClassRenames` in `gaming/steam.nix`, old name to new, with how to find a new name.
- The store's header bar (Browse, Recommendations, ..., search) is recoloured by a few extra rules appended to the theme's `store.css` in `gaming/steam.nix` — the theme leaves it Steam-blue. They target Steam's hashed class names, which change when Steam rebuilds its store: if the bar turns blue again, those names need refreshing (the header renders into `[data-featuretarget="store-menu-v7"]`).

## Heroic (`gaming/heroic.nix`)

- Heroic's own custom themes: the `heroic.css` template, linked in as `~/.config/heroic/themes/caelestia.css`. Every colour variable Heroic has is set from the scheme (a custom theme starts with none of them), and the few things it colours on its own are overridden: scrollbars, the rules between sections, the log boxes, the glyphs in the round play and download icons.
- Not live: Heroic reads the theme when it starts, so a new scheme, or a switch between light and dark, shows the next time it's opened. Closing its window quits it, unless **Exit to System Tray** is on in its settings.
- Nothing to switch on. The themes folder (`~/.config/heroic/config.json`) and the chosen theme (`~/.config/heroic/store/config.json`) are set on every activation, so picking another one in **Accessibility → Select Theme**, or another folder in **Custom Themes Path**, only lasts until the next rebuild. Other `.css` themes dropped in `~/.config/heroic/themes` do show up in that list.
- The theme is chosen only once it has been rendered. A fresh install has no scheme until its first wallpaper, and Heroic is on its own default theme until the first `deploy` or boot after that.
- If Heroic ever opens white, with its text barely visible, the theme is chosen but Heroic no longer knows the folder: a Heroic left open across a deploy can save its older settings back over it. Close it and `deploy` (or reboot) to set it again.
- Warnings and the "planned" anti-cheat status are the scheme's tertiary colour, errors its error colour, and the hovered shade of each is a step towards the text colour. The scheme's own `yellow`, `red` and `green` follow the wallpaper and can come out as other hues, so they aren't used.
- What keeps its own colours: Heroic's logo and its placeholder cover art (images), and the stores' pages and sign-in pages, which are the stores' websites.
- Where Heroic has never run, its `config.json` is started with the themes folder and two of Heroic's own defaults (the Wine prefix folders). Heroic fills in every other setting it finds missing, but would save those two as empty.
