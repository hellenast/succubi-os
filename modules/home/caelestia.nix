{ config, pkgs, lib, inputs, isLaptop, lowMemory, ... }:

# caelestia-shell (bar, launcher, lock screen, notifications, wallpaper
# picker, ...) and caelestia-cli, which drives its dynamic theming: on every
# wallpaper/scheme change the CLI re-themes GTK/Qt, the terminal, Hyprland
# and so on, and renders the user templates in ~/.config/caelestia/templates.
#
# Per-app integrations live with each app (home/apps/*.nix,
# gaming/steam.nix) and plug in through that templates folder and the
# `caelestia.postHooks` option defined here. System-level pieces (fonts,
# dconf, sudo rule for papirus-folders) are in desktop/caelestia.nix.
let
  # Initial ~/.config/caelestia/shell.json. Seeded once instead of managed —
  # see seedCaelestiaShellConfig below. Brightness (bar scrolling, the OSD)
  # and the battery icon are on only on laptops (isLaptop in the machine's
  # hosts/<name>/variables.nix): a desktop has no backlight or battery.
  caelestiaShellSettings = {
    bar.scrollActions.brightness = isLaptop;
    # Which status icons show in the bar. The schema's `statusIcons` list
    # replaced the older `bar.status` object (an unknown key there is what
    # triggers the shell's "unknown config" notification). Reloads replace
    # the whole list rather than merging by id, so every default entry has
    # to be listed, even though only battery can differ from its default.
    bar.statusIcons = [
      { id = "lockStatus"; enabled = true; }
      { id = "audio"; enabled = true; }
      { id = "microphone"; enabled = false; }
      { id = "kbLayout"; enabled = false; }
      { id = "network"; enabled = true; }
      { id = "bluetooth"; enabled = true; }
      { id = "battery"; enabled = isLaptop; }
    ];
    # Which modules show in the bar — same list shape, and the full default
    # list for the same reason.
    bar.entries = [
      { id = "logo"; enabled = true; }
      { id = "workspaces"; enabled = true; }
      { id = "spacer"; enabled = true; }
      { id = "activeWindow"; enabled = true; }
      { id = "spacer"; enabled = true; }
      { id = "tray"; enabled = true; }
      { id = "clock"; enabled = true; }
      { id = "statusIcons"; enabled = true; }
      { id = "power"; enabled = true; }
    ];
    # Only workspaces that have windows (plus the one you're on) in the bar.
    # Hyprland already removes a workspace once you leave it empty, but the
    # bar's default (true) always draws a fixed row of numbered slots,
    # empty or not.
    bar.workspaces.showUnoccupied = false;
    osd.enableBrightness = isLaptop;
    # Celsius and 24-hour time regardless of locale (both default to Auto,
    # a locale-based guess, which en_US turns into °F and a 12-hour clock).
    # Enums since shell e72df8e (2026-11-15); they replaced the booleans
    # useFahrenheit/useTwelveHourClock, which it now ignores.
    services.weatherUnits = "Celsius";
    services.clockFormat = "TwentyFourHour";
    paths.sessionGif = "${shellGifsDir}/session.gif";
    paths.mediaGif = "${shellGifsDir}/media.gif";
    general.sessionGifSpeed = 1;
    general.mediaGifSpeedAdjustment = 120;
    # The Fun page's (home/caelestia-fun), as a new install starts: the
    # windows' own are startingEffects, below.
    background.desktopClock = {
      enabled = true;
      position = "top-right";
      scale = 0.7;
      background.enabled = true;
    };
    background.visualiser = {
      enabled = true;
      autoHide = true;
    };
    background.wallpaperTransition = "Crosswarp";
    lock.useWallpaper = true;
  };
  # What a new install has picked in succubi-effects (home/effects.nix);
  # the ones not here start off.
  startingEffects = {
    border = "gradient";
    wobble = "gentle";
  };
  caelestiaShellSettingsFile = pkgs.writeText "caelestia-shell-seed.json" (builtins.toJSON caelestiaShellSettings);

  # SuccubiOS's version, as the settings window's About page says it: the
  # one line of the VERSION file at the top of the repo.
  succubiosVersion = lib.removeSuffix "\n" (builtins.readFile ../../VERSION);

  # The shell's release, for the same page: the tag flake.nix pins it to
  # ("v2.6.0"), read from flake.lock. The shell's own answer is no use: its
  # Nix build is version "1.0.0" whatever the release. Empty when the
  # input names no tag, and the page then says what the shell does.
  shellVersion =
    let lock = builtins.fromJSON (builtins.readFile ../../flake.lock);
    in lib.removePrefix "v" (lock.nodes.${lock.nodes.root.inputs.caelestia-shell}.original.ref or "");
  shellVersionQml = if shellVersion != "" then ''"${shellVersion}"'' else ''CUtils.version || "…"'';

  # GTK's "animations" setting, which apps take as the desktop asking for
  # reduced motion (Zen among them, home/apps/zen.nix). Game mode turns it
  # off and back on; with lowMemory it stays off (dconf.settings below),
  # so leaving game mode doesn't touch it.
  gtkAnimationsKey = "/org/gnome/desktop/interface/enable-animations";
  gtkAnimationsOff = ''Quickshell.execDetached(["${pkgs.dconf}/bin/dconf", "write", "${gtkAnimationsKey}", "false"]);'';
  gtkAnimationsRestore = lib.optionalString (!lowMemory)
    ''Quickshell.execDetached(["${pkgs.dconf}/bin/dconf", "reset", "${gtkAnimationsKey}"]);'';

  # kitty's background opaque in game mode, like every other window there:
  # its config includes game-mode.conf when it exists (home/terminal.nix),
  # and SIGUSR1 makes every open kitty read its config again. Its process
  # is named .kitty-wrapped (the nixpkgs wrapper). "off" with no file
  # there does nothing, so the shell starting with game mode off doesn't
  # make every kitty reload. The config folder is looked up when it runs,
  # not written in here: with the user's home in it, the script, and the
  # shell package it's patched into, would be different for every
  # username, and an install for someone else would build the shell again
  # instead of copying it from the stick (installer/live.nix).
  kittyGameMode = pkgs.writeShellScript "kitty-game-mode" ''
    conf="''${XDG_CONFIG_HOME:-$HOME/.config}/kitty/game-mode.conf"
    if [ "$1" = on ]; then
      echo "background_opacity 1.0" > "$conf"
    else
      [ -e "$conf" ] || exit 0
      rm -f "$conf"
    fi
    ${pkgs.procps}/bin/pkill -USR1 -x '\.?kitty(-wrapped)?' || true
  '';

  # When the shell's GIFs are hidden (see the patch that uses it): with
  # lowMemory always, otherwise while game mode is on.
  gifsOff = if lowMemory then "true" else "CState.RuntimeState.gameMode";

  # And when the shell's panels keep their shape as they open (see the
  # ContentWindow.qml patch below), for a file that imports the state
  # under no name of its own: RuntimeState as it is. (Written
  # State.RuntimeState, it named nothing there, `State` being QtQuick's
  # type: the line failed, and the panels kept their stretch in game mode
  # on every machine without lowMemory. The desktop VM test now reads the
  # shell's log for lines that fail so.)
  panelsStill = if lowMemory then "true" else "RuntimeState.gameMode";

  # The shell's C++ plugin, where every animation's length comes from: a
  # token times the animation scale of the settings. Game mode has to stop
  # them all, as lowMemory does by starting with that scale at 0, but
  # without touching the setting, which the shell would write to
  # shell.json for good. So the lengths get a hold of their own:
  # setStill(true) makes each read 0 (and effectiveScale, for the few
  # places that multiply a length of their own by the scale), setStill(false)
  # gives them back. One hold for every screen's copy of the lengths.
  # home/caelestia-game-mode/StillAnims.qml sets it from game mode.
  #
  # Before this, game mode zeroed the three components most animations go
  # through, one file at a time; whatever gave an animation a length of its
  # own kept moving (a button's ripple, the switches, the launcher's list,
  # a notification coming in, the lock screen, the settings' pages), which
  # a lowMemory machine never showed.
  #
  # The plugin also has the programs the shell starts for a few things,
  # for a shell.json that names none (general.apps; the settings window's
  # Apps page changes them). Two of its own aren't on this system, and
  # what they were for did nothing:
  #
  # - terminal: foot. The launcher starts terminal programs (btop, say)
  #   and the calculator's result in it. kitty here (home/terminal.nix).
  # - playback: mpv. The play button on a recording in the utilities
  #   panel. xdg-open here: whatever plays videos on this machine, VLC
  #   with home/apps/media.nix.
  stillPlugin = plugin: plugin.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace plugin/src/Caelestia/Config/generalconfig.hpp \
        --replace-fail 'CONFIG_PROPERTY(QStringList, terminal, { u"foot"_s })' 'CONFIG_PROPERTY(QStringList, terminal, { u"kitty"_s })' \
        --replace-fail 'CONFIG_PROPERTY(QStringList, playback, { u"mpv"_s })' 'CONFIG_PROPERTY(QStringList, playback, { u"xdg-open"_s })'

      # A setting of our own: the Notifications page's "Messages only from
      # Beeper" (home/caelestia-beeper).
      substituteInPlace plugin/src/Caelestia/Config/notifsconfig.hpp \
        --replace-fail '    CONFIG_GLOBAL_PROPERTY(bool, actionOnClick, false)' '    CONFIG_GLOBAL_PROPERTY(bool, actionOnClick, false)
          CONFIG_GLOBAL_PROPERTY(bool, beeperOnly, false)'

      substituteInPlace plugin/src/Caelestia/Config/appearanceconfig.hpp \
        --replace-fail 'class AnimDurations : public settings::ObjectNode {' 'class AnimStill : public QObject {
          Q_OBJECT

      public:
          static AnimStill* instance() {
              static AnimStill self;
              return &self;
          }

          bool still = false;

      Q_SIGNALS:
          void changed();
      };

      class AnimDurations : public settings::ObjectNode {' \
        --replace-fail '    Q_PROPERTY(int expressiveSlowEffects READ expressiveSlowEffects NOTIFY valuesChanged)' '    Q_PROPERTY(int expressiveSlowEffects READ expressiveSlowEffects NOTIFY valuesChanged)
          Q_PROPERTY(qreal effectiveScale READ effectiveScale NOTIFY valuesChanged)' \
        --replace-fail '    void bindTokens(AnimDurationTokens* tokens);' '    void bindTokens(AnimDurationTokens* tokens);

          [[nodiscard]] qreal effectiveScale() const;
          Q_INVOKABLE void setStill(bool still);'
      substituteInPlace plugin/src/Caelestia/Config/appearanceconfig.cpp \
        --replace-fail 'void AnimDurations::bindTokens(AnimDurationTokens* tokens) {' 'qreal AnimDurations::effectiveScale() const {
          return AnimStill::instance()->still ? 0 : m_scale;
      }

      void AnimDurations::setStill(bool still) {
          auto* const hold = AnimStill::instance();
          if (hold->still == still)
              return;
          hold->still = still;
          Q_EMIT hold->changed();
      }

      void AnimDurations::bindTokens(AnimDurationTokens* tokens) {
          connect(AnimStill::instance(), &AnimStill::changed, this, &AnimDurations::valuesChanged, Qt::UniqueConnection);'

      # The ten lengths, each a token times the scale: times the scale
      # in effect.
      sed -i '/^void AnimDurations::bindTokens/,$ s/ \* m_scale)/ * effectiveScale())/' plugin/src/Caelestia/Config/appearanceconfig.cpp
      [ "$(grep -c ' \* effectiveScale())' plugin/src/Caelestia/Config/appearanceconfig.cpp)" = 10 ] \
        || { echo "appearanceconfig.cpp: the animation lengths aren't the ten this patch knows" >&2; exit 1; }

      # Two fingers on a touchpad move the shell's lists as far as they
      # move other apps' pages (the file says how).
      cp ${./caelestia-touchpad/touchpadscroll.cpp} plugin/src/Caelestia/touchpadscroll.cpp
      substituteInPlace plugin/src/Caelestia/CMakeLists.txt \
        --replace-fail '        toaster.cpp' '        toaster.cpp
              touchpadscroll.cpp'
    '';
  });

  # The same condition for the shell's transparency, off wherever blur is
  # (see the Colours.qml patch below).
  shellOpaque = gifsOff;

  # What game mode does outside Hyprland and the shell, on and off.
  gameModeAppsOn = ''${gtkAnimationsOff}
        Quickshell.execDetached(["${kittyGameMode}", "on"]);'';
  gameModeAppsOff = ''${gtkAnimationsRestore}
            Quickshell.execDetached(["${kittyGameMode}", "off"]);'';

  # The shell's two GIFs: the power menu's (in place of its spinning girl)
  # and the media player's (in place of its cat). Kept in ./caelestia-gifs/
  # and linked into ~/.local/share/caelestia/gifs/ below.
  #
  # Speeds: the power menu's GIF plays at general.sessionGifSpeed (the
  # shell's 0.7 slows down its own very fast spin; 1 plays ours at its own
  # pace); the media player's at the music's BPM divided by
  # general.mediaGifSpeedAdjustment (the shell's 300 suits its cat's quick
  # two-frame loop; at 120 ours plays at its own speed for a 120 BPM song,
  # so a one-second loop made of two beats stays on the beat at any tempo).
  shellGifsDir = "${config.xdg.dataHome}/caelestia/gifs";
  legacyShellGifsDir = "${config.home.homeDirectory}/Pictures/GIFs";

  # caelestia-cli, patched. Its Thunar style (templates/thunar.css, rendered
  # into ~/.config/gtk-3.0 and gtk-4.0) has the file view and the sidebar
  # start invisible and fade in through an animation; with GTK's
  # animations off (game mode, lowMemory: gtkAnimationsKey below) GTK
  # skips animations, so they never appeared: an empty Thunar. Visible by
  # default instead, and the animation fades in from invisible (`both`
  # holds that first frame through its delay), so with animations on it
  # looks the same. The shell's with-cli package takes this one too, since
  # the shell runs its own copy on wallpaper changes. Added to the
  # package's own patchPhase, which replaces the default one, so a
  # postPatch would never run.
  #
  # dontCheckPythonMetadata: nixpkgs now checks that a Python package's
  # name here is the one its own metadata gives, and this one's isn't
  # ("caelestia-cli" here, "caelestia" there), which fails its build.
  # Upstream's packaging, at a release that won't change (flake.nix).
  caelestiaCli = inputs.caelestia-shell.inputs.caelestia-cli.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
    dontCheckPythonMetadata = true;
    patchPhase = (old.patchPhase or "") + ''

      substituteInPlace src/caelestia/data/templates/thunar.css \
        --replace-fail '    opacity: 0;
      ' "" \
        --replace-fail 'ease forwards;' 'ease both;' \
        --replace-fail '@keyframes fading {' '@keyframes fading {
          from {
              opacity: 0;
          }'

      # The scheme a new install starts with is "dynamic", the one made
      # from the wallpaper, in its "hard" flavour (near-black surfaces),
      # where the CLI's own default is Catppuccin Mocha whatever the
      # wallpaper is. Until a wallpaper is chosen there
      # is nothing to make colours from, so it holds Catppuccin Mocha's in
      # the meantime; the first wallpaper (home/hyprland.nix picks one at
      # the first login) makes its own. A scheme chosen in the shell is
      # saved and never comes through here.
      substituteInPlace src/caelestia/utils/scheme.py \
        --replace-fail 'self._name = "catppuccin"' 'self._name = "dynamic"' \
        --replace-fail 'self._flavour = "mocha"' 'self._flavour = "hard"' \
        --replace-fail 'self._variant = "tonalspot"
                  self._colours = read_colours_from_file(self.get_colours_path())' 'self._variant = "tonalspot"
                  self._colours = read_colours_from_file(scheme_data_dir / "catppuccin" / "mocha" / "dark.txt")'
    '';
  });

  # A Python interpreter that can import caelestia-cli's own modules (its
  # site-packages plus dependencies, the same set its wrapper loads), so
  # renderCaelestiaTemplates can call the CLI's real rendering code.
  caelestiaCliPython = let
    cli = config.programs.caelestia.cli.package;
    python = lib.findFirst (p: (p.pname or "") == "python3") pkgs.python3 cli.propagatedBuildInputs;
    modules = python.pkgs.requiredPythonModules (builtins.filter (p: p ? pythonModule) cli.propagatedBuildInputs);
  in pkgs.writeShellScript "caelestia-cli-python" ''
    export PYTHONPATH=${lib.makeSearchPath python.sitePackages ([ cli ] ++ modules)}
    exec ${python.interpreter} "$@"
  '';
in
{
  imports = [ inputs.caelestia-shell.homeManagerModules.default ];

  # The CLI has a single postHook string, run through a shell after every
  # scheme change. Modules add their own commands here instead, and they're
  # joined below. Each is started in the background, so a slow one can't
  # hold up the scheme change or the others.
  options.caelestia.postHooks = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Shell commands run in the background after every caelestia scheme change.";
  };

  config = {
    programs.caelestia = {
      enable = true;
      cli.enable = true;
      # Patched (caelestiaCli above); the shell's own copy too (package).
      cli.package = caelestiaCli;

      # The module would run the shell as a systemd user service tied to
      # graphical-session.target, but that target never activates here
      # (greetd execs Hyprland directly — see desktop/session.nix). The
      # shell really starts from the dots' hypr/hyprland/execs.lua
      # (`caelestia shell -d`), as a Hyprland child. So the unit would be
      # dead weight, and any env vars must be set through hl.env() in
      # hypr-user.lua (home/hyprland.nix) to reach the shell.
      systemd.enable = false;

      # Patched so the "Keep awake" toggle (utilities panel) actually stops
      # the shell's idle timeouts (lock at 3min, screen off at 5min, ...).
      #
      # Upstream, the toggle puts a Wayland idle inhibitor on an invisible
      # 0x0 window (daemons/IdleInhibit.qml), and the IdleMonitors are
      # meant to respect it. But a 0x0 window never gets a buffer, so it's
      # never mapped, and Hyprland ignores inhibitors on unmapped surfaces
      # (recheckIdleInhibitorStatus() in src/managers/input/IdleInhibitor.cpp).
      # The toggle flips but nothing is inhibited; it only seemed to work
      # while media played, because general.idle.inhibitWhenAudio pauses
      # the timeouts then. The patch makes IdleMonitors check the toggle's
      # state (RuntimeState.inhibitIdle) directly. The import is qualified
      # so nothing in Caelestia.State can shadow a type the file already
      # uses from its other imports.
      #
      # Still needed as of shell e72df8e (2026-11-15), which moved both
      # files from modules/ and services/ into daemons/: the inhibitor is
      # still on a 0x0 window.
      #
      # Also patched: the battery popout and bar icon on a laptop with a
      # charge limit (system/power.nix). Plugged in and held at or above
      # the limit, the battery isn't charging and never will be full. The
      # ASUS firmware's status for that flips every few seconds between
      # "Not charging" and "Discharging", and UPower passes it on as
      # "pending charge" (or "fully charged" from 90% up) and
      # "discharging" with no time to empty, since the charger is in. The
      # popout only knows "has a time", "is at 100%" and otherwise
      # "Calculating time until charged...", so it said that for as long
      # as the charger was in, and the icon flickered between charging
      # and not. Now, on the charger, anything but "charging" below 100%
      # is "Plugged in, not charging", and the icon has the bolt only
      # while it really charges.
      #
      # Also added: the count of ~/.succubi-os commits not deployed on this
      # machine (system/nix.nix's succubi-updates writes it), as an icon with
      # the number as a badge, the last of the status icons (dimmed and
      # without the badge at 0, `sync` while deploying, a dot when running
      # uncommitted changes). Hovering it lists the commits, or says "Up to date!", with Check now
      # and Deploy buttons; Deploy (enabled when there's something to deploy)
      # pulls and deploys them (deploy-from-bar, with polkit's password dialog). The settings window's
      # Updates page says the same, with the same two buttons, the whole
      # list and what the machine runs now. The QML is in ./caelestia-succubi-updates. It's
      # in the code, not the statusIcons list above, because shell.json is
      # only seeded once: a new entry there wouldn't reach the machines
      # that already have one.
      #
      # And, just above it, the same way: the health icon for the backups,
      # snapshots and drives (system/disk-health.nix's system-health writes
      # what it shows). Dimmed when all is well, the error colour when
      # something needs doing; hovering lists each check, with Check now
      # and Back up now buttons. The QML is in ./caelestia-system-health.
      package = (inputs.caelestia-shell.packages.${pkgs.stdenv.hostPlatform.system}.with-cli.override {
        caelestia-cli = caelestiaCli;
      }).overrideAttrs (old: {
        # The plugin with game mode's hold on the animations (stillPlugin,
        # above), in place of the shell's own: among what it's built
        # with, and as what else asks the package for (the install
        # window, installer/wizard).
        buildInputs = map (input: if input == old.passthru.plugin then stillPlugin input else input) old.buildInputs;
        passthru = old.passthru // { plugin = stillPlugin old.passthru.plugin; };

        postPatch = (old.postPatch or "") + ''
          substituteInPlace daemons/IdleMonitors.qml \
            --replace-fail 'import Caelestia.Services' 'import Caelestia.Services
          import Caelestia.State as State' \
            --replace-fail 'readonly property bool enabled: {' 'readonly property bool enabled: {
                  if (State.RuntimeState.inhibitIdle)
                      return false;'

          substituteInPlace modules/bar/popouts/Battery.qml \
            --replace-fail 'return Tr.tr("Calculating time until charged...");' 'if (dev.state !== UPowerDeviceState.Charging)
                          return Tr.tr("Plugged in, not charging");
                      return Tr.tr("Calculating time until charged...");'
          substituteInPlace modules/bar/components/status/BatteryStatus.qml \
            --replace-fail '[UPowerDeviceState.Charging, UPowerDeviceState.FullyCharged, UPowerDeviceState.PendingCharge].includes(UPower.displayDevice.state)' 'UPower.displayDevice.state === UPowerDeviceState.Charging'

          # Brightness 0 in the shell (slider, scroll, brightness keys) is
          # 1% on the backlight: at a raw 0 intel_backlight turns the panel
          # off. The clamp is here because brightnessctl's -n floor reads
          # "1%" as a raw 1, and as a separate argument (-n 1%) it isn't
          # read at all and swallows the command after it.
          substituteInPlace services/Brightness.qml \
            --replace-fail '["brightnessctl", "s", `''${rounded}%`]' '["brightnessctl", "s", `''${Math.max(1, rounded)}%`]'

          # The logo at the top of the bar (system/branding.nix), bigger:
          # 32px of the bar's 40 instead of 19. Upstream sizes a distro
          # logo for a compact glyph like the snowflake, and ours is mostly
          # wingspan, so at 19px the heart was a few pixels. The caelestia
          # logo's own size (1.6) is left alone.
          substituteInPlace modules/bar/components/OsIcon.qml \
            --replace-fail 'Tokens.font.body.large.pointSize * 1.2)' 'Tokens.font.body.large.pointSize * 2)'

          # quickshell never stops a Process's command when it exits, on
          # SIGTERM or SIGKILL, so every bar that ended (a deploy's restart,
          # a logout, `caelestia shell -k`) left its `nmcli monitor` running
          # forever, twenty of them by the end of an evening. setpriv
          # has the kernel send it SIGTERM when its parent, the bar, dies.
          # It execs nmcli, so the bar still reads nmcli's own output. The
          # VPN one runs only while a VPN provider is selected.
          substituteInPlace services/Nmcli.qml services/VPN.qml \
            --replace-fail 'command: ["nmcli", "monitor"]' 'command: ["${pkgs.util-linux}/bin/setpriv", "--pdeathsig", "TERM", "--", "nmcli", "monitor"]'

          # A Wi-Fi password: "Connection failed. Please check your
          # password", whatever the password. Before it connects, the shell
          # asks nmcli whether the network is saved already, and the "no" of
          # a new one counted as the connection having failed; and one that
          # took more than 4 seconds, as many do, was given up on and
          # deleted while it was coming up. Now only connecting can fail at
          # connecting, and it has 45 seconds: nmcli mostly knows sooner,
          # and then so does the window. Each try has that time to itself,
          # and one that failed no longer leaves the clock running, which
          # would delete the next one.
          substituteInPlace services/Nmcli.qml \
            --replace-fail 'if (!success && cmdIsConnection && root.pendingConnection) {' 'if (!success && (proc.cmdArgs[2] === "up" || proc.cmdArgs[3] === "connect") && root.pendingConnection) {' \
            --replace-fail 'interval: 4000' 'interval: 45000' \
            --replace-fail 'connectionCheckTimer.start();' 'connectionCheckTimer.restart();' \
            --replace-fail '
                  executeCommand([root.nmcliCommandConnection, "up", connectionName], result => {
                      if (callback)' '
                  executeCommand([root.nmcliCommandConnection, "up", connectionName], result => {
                      if (!result.success) {
                          connectionCheckTimer.stop();
                          immediateCheckTimer.stop();
                          root.pendingConnection = null;
                      }
                      if (callback)'

          # Game mode (utilities panel) applies a list of Hyprland options:
          # animations, blur, shadows, gaps and rounding off, tearing
          # allowed. A low-memory machine (lowMemory, home/hyprland.nix) has
          # two more, which are rules rather than options and so can't go
          # in that list: windows opaque (instead of the dots' 0.95, which
          # without blur costs nothing measurable but shows the wallpaper
          # sharply through text), and no gaps around a window alone on its workspace
          # (the dots keep 20px there). Game mode now adds the same rules,
          # replacing the dots' ones. Turning it off reloads Hyprland's
          # config, which puts the dots' rules back; a reload while it's
          # on applies them again, like its options.
          substituteInPlace daemons/GameMode.qml \
            --replace-fail 'Hypr.extras.applyOptions(GlobalConfig.utilities.gameMode.options);' 'Hypr.extras.applyOptions(GlobalConfig.utilities.gameMode.options);
                  Quickshell.execDetached(["hyprctl", "eval", "hl.window_rule({ match = { fullscreen = false }, opacity = \"1.0 override\" }) hl.workspace_rule({ workspace = \"w[tv1]s[false]\", gaps_out = 0 }) hl.workspace_rule({ workspace = \"f[1]s[false]\", gaps_out = 0 }) hl.config({ decoration = { dim_inactive = false, glow = { enabled = false }, wobble = { enabled = false }, motion_blur = { enabled = false } }, general = { col = { active_border = require(\"variables\").activeWindowBorderColour } } })"]);'

          # The frame around the screen loses its rounded corners in game
          # mode (the shell's own, since 2.6.0). Where that frame is square,
          # so is what hangs from it: the launcher, the dashboard, the
          # bar's popouts and the other panels kept their rounded corners,
          # and the curve they join the frame with, next to a frame without
          # any. Square in game mode, when it turns rounding off, and
          # wherever the frame's rounding is 0, as with lowMemory
          # (lowMemoryCaelestiaSettings, below).
          substituteInPlace modules/drawers/ContentWindow.qml \
            --replace-fail '    readonly property real roundingScale: ' '    readonly property bool squared: (RuntimeState.gameMode && GlobalConfig.utilities.gameMode.options["decoration:rounding"] === 0) || contentItem.Config.border.rounding === 0
              readonly property real roundingScale: ' \
            --replace-fail 'radius: Tokens.rounding.extraLarge' 'radius: root.squared ? 0 : Tokens.rounding.extraLarge' \
            --replace-fail 'smoothing: root.contentItem.Config.border.smoothing' 'smoothing: root.squared ? 0 : root.contentItem.Config.border.smoothing'

          # With their slide gone (the next patch), those panels still
          # moved: the shell stretches a panel by how fast it travels, and
          # a panel that appears at once then grows as its content loads
          # was pulled about 1% out of shape and sprang back over a quarter
          # of a second, most visibly the utilities panel in the bottom
          # right corner. That stretch isn't an animation with a duration,
          # so nothing below reaches it: its scale is 0 instead, in game
          # mode and with lowMemory.
          substituteInPlace modules/drawers/ContentWindow.qml \
            --replace-fail 'deformScale: (deformAmount * Config.appearance.deformScale) / 10000' 'deformScale: ${panelsStill} ? 0 : (deformAmount * Config.appearance.deformScale) / 10000'

          # Beeper has the messages of WhatsApp, Discord and Signal too:
          # with the apps of those open as well, each was notified twice.
          # A switch, off to start with (a Beeper with no Discord in it
          # would leave Discord's unsaid), drops theirs while Beeper runs.
          cp ${./caelestia-beeper/SuccubiMessages.qml} services/SuccubiMessages.qml
          substituteInPlace services/Notifs.qml \
            --replace-fail 'onNotification: notif => {' 'onNotification: notif => {
                      if (SuccubiMessages.isDouble(notif))
                          return;'
          substituteInPlace modules/nexus/pages/services/NotificationsPage.qml \
            --replace-fail '        StepperRow {
                      label: Tr.tr("Default timeout")' '        ToggleRow {
                      text: "Messages only from Beeper"
                      subtext: "While it runs, nothing from Vesktop, Discord, ZapZap or Signal"
                      checked: GlobalConfig.notifs.beeperOnly
                      onToggled: GlobalConfig.notifs.beeperOnly = checked
                  }

                  StepperRow {
                      label: Tr.tr("Default timeout")'

          # The extras of the settings window's Fun page are off in game
          # mode: the clock and the music bars on the desktop, a video
          # wallpaper's motion, the song's name when it changes and the
          # wallpaper on the lock screen. (Transitions and the panels'
          # stretch go with the animations, the windows' effects with
          # Hyprland's.) The settings are left as they are.
          substituteInPlace modules/background/Background.qml \
            --replace-fail 'import Caelestia.Config' 'import Caelestia.Config
          import Caelestia.State as CState' \
            --replace-fail 'active: Config.background.desktopClock.enabled' 'active: Config.background.desktopClock.enabled && !CState.RuntimeState.gameMode'
          substituteInPlace modules/background/Visualiser.qml \
            --replace-fail 'import Caelestia.Config' 'import Caelestia.Config
          import Caelestia.State as CState' \
            --replace-fail 'shouldBeActive: Config.background.visualiser.enabled &&' 'shouldBeActive: !CState.RuntimeState.gameMode && Config.background.visualiser.enabled &&'
          substituteInPlace components/widgets/WallpaperImpl.qml \
            --replace-fail 'playing: PersistentState.wallpaperPlaying && root.playing' 'playing: PersistentState.wallpaperPlaying && root.playing && !RuntimeState.gameMode'
          substituteInPlace services/Players.qml \
            --replace-fail 'import Caelestia.Config' 'import Caelestia.Config
          import Caelestia.State as CState' \
            --replace-fail 'if (!GlobalConfig.utilities.toasts.nowPlaying)' 'if (!GlobalConfig.utilities.toasts.nowPlaying || CState.RuntimeState.gameMode)'
          substituteInPlace modules/lock/LockSurface.qml \
            --replace-fail 'Config.lock.useWallpaper ? wallpaperBackground' 'Config.lock.useWallpaper && !RuntimeState.gameMode ? wallpaperBackground'

          # Game mode turns Hyprland's animations off; this does the same
          # for the shell's own, all of them: every length the shell takes
          # from its tokens reads 0 while it's on (stillPlugin, above, and
          # the daemon that tells it when), so drawers, popouts and the
          # rest still open and close, just at once. The few places that
          # multiply a length of their own by the animation scale ask for
          # the scale in effect. Left alone: the few with a fixed length
          # (the keyboard-layout popout, loading spinners).
          cp ${./caelestia-game-mode/StillAnims.qml} daemons/StillAnims.qml
          substituteInPlace shell.qml \
            --replace-fail '    GameMode {}' '    GameMode {}
              StillAnims {}'
          for f in components/controls/CircularIndicator.qml components/widgets/WallpaperImpl.qml \
              modules/bar/components/workspaces/Workspace.qml modules/lock/center/InputField.qml; do
            substituteInPlace $f \
              --replace-fail 'Tokens.anim.durations.scale' 'Tokens.anim.durations.effectiveScale'
          done
          if grep -rn 'anim\.durations\.scale' --include='*.qml' components modules services daemons | grep -v 'modules/nexus/'; then
            echo "The lines above still multiply by the animation scale as set, not as in effect (game mode)." >&2
            exit 1
          fi

          # The power menu's and the media player's GIFs (caelestia-gifs/)
          # gone in game mode, and always with lowMemory: not loaded at all,
          # so nothing is decoded or kept in memory for them, rather than
          # frozen on a frame. The power menu already does without one when
          # its path is empty; the media player's space stays empty. The
          # media player also lets go of the beat tracker, which analyses
          # the audio only to pace its GIF to the music.
          for f in modules/dashboard/dash/Media.qml modules/session/Content.qml; do
            substituteInPlace $f \
              --replace-fail 'import Caelestia.Config' 'import Caelestia.Config
          import Caelestia.State as CState'
          done
          substituteInPlace modules/dashboard/dash/Media.qml \
            --replace-fail 'source: Paths.absolutePath(Config.paths.mediaGif)' 'source: ${gifsOff} ? "" : Paths.absolutePath(Config.paths.mediaGif)
                  visible: !(${gifsOff})' \
            --replace-fail 'service: Audio.beatTracker' 'service: ${gifsOff} ? null : Audio.beatTracker'
          substituteInPlace modules/session/Content.qml \
            --replace-fail 'active: Config.paths.sessionGif.trim() !== ""' 'active: !(${gifsOff}) && Config.paths.sessionGif.trim() !== ""'

          # The shell's own transparency (Wallpaper & style, in its
          # settings) off in game mode, and always with lowMemory, like
          # the windows' above. It's made to sit on blur, which is off
          # there: without it the bar, the panels and the lock screen
          # show the wallpaper and the windows behind sharply through
          # their text. The setting itself is left alone, so it's back
          # as game mode goes off, and its switch in the settings shows
          # the setting rather than what's in effect, or it would read
          # off in game mode and turn the setting off when clicked on.
          substituteInPlace services/Colours.qml \
            --replace-fail 'import Caelestia.Config' 'import Caelestia.Config
          import Caelestia.State as CState' \
            --replace-fail 'readonly property bool enabled: Tokens.transparency.enabled' 'readonly property bool enabled: Tokens.transparency.enabled && !(${shellOpaque})'
          substituteInPlace modules/nexus/pages/WallpaperAndStyle.qml \
            --replace-fail 'checked: Colours.transparency.enabled' 'checked: GlobalConfig.appearance.transparency.enabled'

          # Game mode also tells apps to cut their animations, through
          # GTK's animations setting (gtkAnimationsKey above), which they
          # follow live, and makes kitty's background opaque
          # (kittyGameMode). Undone when it's turned off, and when the
          # shell starts with it off, in case the shell went down with it
          # on.
          substituteInPlace daemons/GameMode.qml \
            --replace-fail 'function applyGameMode(): void {' 'function applyGameMode(): void {
                  ${gameModeAppsOn}' \
            --replace-fail 'Hypr.extras.message("reload");' 'Hypr.extras.message("reload");
                      ${gameModeAppsOff}' \
            --replace-fail 'Component.onCompleted: syncState(false)' 'Component.onCompleted: {
                  if (!RuntimeState.gameMode) {
                      ${gameModeAppsOff}
                  }
                  syncState(false);
              }'

          cp ${./caelestia-succubi-updates/SuccubiUpdates.qml} services/SuccubiUpdates.qml
          cp ${./caelestia-succubi-updates/SuccubiUpdatesStatus.qml} modules/bar/components/status/SuccubiUpdatesStatus.qml
          cp ${./caelestia-succubi-updates/SuccubiUpdatesPopout.qml} modules/bar/popouts/SuccubiUpdatesPopout.qml
          cp ${./caelestia-system-health/SystemHealth.qml} services/SystemHealth.qml
          cp ${./caelestia-system-health/SystemHealthStatus.qml} modules/bar/components/status/SystemHealthStatus.qml
          cp ${./caelestia-system-health/SystemHealthPopout.qml} modules/bar/popouts/SystemHealthPopout.qml

          # The settings window's Updates page, where the shell has a
          # "Page under construction": what the bar's popout says, with its
          # two buttons. And no Plugins page, which is another of those, for
          # plugins the shell doesn't have yet. The window finds a page's
          # content by its place in the list, so both lists change alike.
          cp ${./caelestia-succubi-updates/UpdatesPage.qml} modules/nexus/pages/UpdatesPage.qml
          substituteInPlace modules/nexus/PageRegistry.qml \
            --replace-fail 'description: Tr.tr("System updates"),' 'description: "Commits to deploy, running version",' \
            --replace-fail '        {
                      label: Tr.tr("Plugins"),
                      icon: "extension",
                      description: Tr.tr("Manage plugins"),
                      category: "system"
                  },
          ' ""
          substituteInPlace modules/nexus/PageCompRegistry.qml \
            --replace-fail '        Component {
                      PlaceholderComp {}
                  },
                  Component {
                      PlaceholderComp {}
                  },' '        Component {
                      // Updates
                      StackPage {
                          Component {
                              UpdatesPage {}
                          }
                      }
                  },'

          # Nor Wallpaper & style's Colours button, whose page is one more of
          # those. The page itself stays, with nothing that opens it.
          substituteInPlace modules/nexus/pages/WallpaperAndStyle.qml \
            --replace-fail '            IconTextButton {
                          icon: "palette"
                          text: Tr.tr("Colours")
                          font: Tokens.font.body.large
                          isRound: true
                          shapeMorph: true
                          type: IconTextButton.Tonal
                          horizontalPadding: Tokens.padding.extraLarge
                          verticalPadding: Tokens.padding.medium
                          onClicked: root.nState.openSubPage(3) // Colours page
                      }
          ' ""

          # No fade-out for an item a list drops, in the launcher's results
          # and the lock screen's notifications. With one, a list that
          # changed again while an item was still fading (typing on, a
          # second notification going) could leave that item where it was
          # for good, drawn over the one that took its place. It goes at
          # once now, and the others still slide into place. In the
          # launcher the list turns its two transitions on itself after
          # the first search, by hand, which would also undo what the
          # next patch gives them: that goes, and its fade-in is on from
          # the start.
          substituteInPlace modules/launcher/AppList.qml \
            --replace-fail '            PropertyAction {
                          targets: [root.add, root.remove]
                          property: "enabled"
                          value: true
                      }
          ' "" \
            --replace-fail '    add: Transition {
                  enabled: !root.state
          ' '    add: Transition {
          ' \
            --replace-fail '    remove: Transition {
                  enabled: !root.state' '    remove: Transition {
                  enabled: false'
          substituteInPlace modules/lock/NotifDock.qml \
            --replace-fail 'remove: Transition {' 'remove: Transition {
                          enabled: false'

          # And no transition at all in a list while animations have no
          # length (game mode, lowMemory: the scale in effect is 0). A
          # list moves its items with transitions, and one that takes no
          # time ends before the list has noted it started: an item the
          # change moved out of sight was then never taken away, and
          # stayed where it had been, drawn over the one now there (in
          # the launcher: type a letter, delete it, and an app from the
          # first results sat on top of another). Without a transition
          # the list puts each item where it goes itself, which is what
          # an animation of no length was meant to look like.
          #
          # Every list of the shell's with transitions, and each of
          # their transitions but the two fade-outs taken out above.
          moving='GlobalConfig.appearance.anim.durations.effectiveScale > 0'
          lists="components/filedialog/FolderContents.qml modules/bar/components/Tray.qml modules/bar/popouts/kblayout/KbLayout.qml
            modules/launcher/AppList.qml modules/lock/NotifDock.qml modules/nexus/common/ItemList.qml modules/nexus/common/ListEditor.qml
            modules/notifications/Content.qml modules/utilities/cards/RecordingList.qml"
          for list in $lists; do
            grep -q '^import Caelestia.Config$' "$list" || { echo "$list doesn't import Caelestia.Config, which the patch below needs" >&2; exit 1; }
            awk -v moving="$moving" '
              { line[NR] = $0 }
              END {
                for (i = 1; i <= NR; i++) {
                  print line[i]
                  if (line[i] ~ /^ *(add|remove|move|displaced|addDisplaced|removeDisplaced|moveDisplaced|populate): Transition \{$/ && line[i + 1] !~ /^ *enabled:/) {
                    match(line[i], /^ */)
                    printf "%*s    enabled: %s\n", RLENGTH, "", moving
                  }
                }
              }' "$list" > "$list.new"
            mv "$list.new" "$list"
          done
          given=$(cat $lists | grep -cF "enabled: $moving")
          all=$(cat $lists | grep -cE '^ *(add|remove|move|displaced|addDisplaced|removeDisplaced|moveDisplaced|populate): Transition \{$')
          if [ "$given" != 29 ] || [ "$all" != 31 ]; then
            echo "The shell's lists have $all transitions, $given of them now off with the animations: not the 31 and 29 this patch knows." >&2
            exit 1
          fi
          # A list with transitions that isn't among those: the shell has a new one.
          others=$(grep -rlE '^ *(add|remove|move|displaced|addDisplaced|removeDisplaced|moveDisplaced|populate): Transition \{$' --include='*.qml' . | sed 's|^\./||' | grep -vxF "$(printf '%s\n' $lists)" || true)
          if [ -n "$others" ]; then
            echo "Lists with transitions this patch doesn't know: $others" >&2
            exit 1
          fi

          # The lock screen's notifications, one line each under their
          # app's name: the lines of one app were drawn on top of each
          # other whenever game mode was on. A line appears by growing
          # from no height to its text's, and that animation starts
          # before the text has a height, so it grows to none. With time
          # to run, it picks the height up on the way; game mode gives
          # animations no time, and the line stayed at no height for
          # good, with the next one drawn 4 pixels below it. Once the
          # line has appeared, its height is its text's (a line going
          # away keeps shrinking to nothing, as before).
          substituteInPlace modules/lock/NotifGroup.qml \
            --replace-fail '                    ParallelAnimation {
                                  running: true
          ' '                    ParallelAnimation {
                                  running: true
                                  onFinished: {
                                      if (!notif.modelData?.closed)
                                          notif.Layout.preferredHeight = Qt.binding(() => notif.implicitHeight);
                                  }
          '

          # With no wallpaper chosen yet, the shell shows a picture of
          # its own and chooses it too, by running the CLI. A new
          # install's first login has no choice yet, and its own pick
          # (home/first-wallpaper.nix) then ran against the shell's:
          # either could come last, so a machine could start on the
          # shell's picture, with a scheme made from it. The picture
          # shown meanwhile is SuccubiOS's own wallpaper, and the shell
          # chooses nothing: the first login's pick is the only one.
          substituteInPlace services/Wallpapers.qml \
            --replace-fail 'Quickshell.shellPath("assets/wallpaper.webp")' '"${import ../system/branding/wallpaper.nix { inherit pkgs; }}"' \
            --replace-fail '                wall = root.fallback;
                          Quickshell.execDetached(["caelestia", "wallpaper", "-f", root.fallback, ...root.smartArg]);' '                wall = root.fallback;' \
            --replace-fail '            root.previewColourLock = false;
                      Quickshell.execDetached(["caelestia", "wallpaper", "-f", root.fallback, ...root.smartArg]);' '            root.previewColourLock = false;'

          # A tray icon's menu read each entry's text, icon and state as
          # if the entry were always there. A program that rebuilds its
          # menu, or is closed, with the menu open takes entries away
          # before the shell has taken their lines down, and for that
          # moment every such line failed: a dozen "TypeError: Cannot read
          # property ... of null" in the shell's log each time. They ask
          # first now, and an entry that's gone reads as an empty one.
          substituteInPlace modules/bar/popouts/TrayMenu.qml \
            --replace-fail 'implicitHeight: modelData.isSeparator ? 1' 'implicitHeight: modelData?.isSeparator ? 1' \
            --replace-fail 'color: modelData.isSeparator ?' 'color: modelData?.isSeparator ?' \
            --replace-fail 'active: !item.modelData.isSeparator' 'active: !item.modelData?.isSeparator' \
            --replace-fail 'disabled: !item.modelData.enabled' 'disabled: !item.modelData?.enabled' \
            --replace-fail 'if (entry.hasChildren)' 'if (entry?.hasChildren)' \
            --replace-fail 'item.modelData.triggered();' 'item.modelData?.triggered();' \
            --replace-fail 'active: item.modelData.icon !== ""' 'active: (item.modelData?.icon ?? "") !== ""' \
            --replace-fail 'source: item.modelData.icon' 'source: item.modelData?.icon ?? ""' \
            --replace-fail 'item.modelData.enabled ? Colours.palette.m3onSurface' 'item.modelData?.enabled ? Colours.palette.m3onSurface' \
            --replace-fail 'text: item.modelData.text' 'text: item.modelData?.text ?? ""' \
            --replace-fail 'active: item.modelData.hasChildren' 'active: item.modelData?.hasChildren ?? false'
          # And the same of the icon itself, where each icon's menu is
          # kept: its name and its menu, asked of an icon that had just
          # gone.
          substituteInPlace modules/bar/popouts/Content.qml \
            --replace-fail 'root.trayItemsToIndices[modelData.id]' 'root.trayItemsToIndices[modelData?.id]' \
            --replace-fail 'trayItem: trayMenu.modelData.menu' 'trayItem: trayMenu.modelData?.menu ?? null'

          # The settings window's About page is about SuccubiOS: its logo,
          # still (the system's, in the scheme's colour, as in the bar),
          # where the shell's own was, animated; its name and version
          # (../../VERSION) under it, where the shell's were; and its
          # version once more among the software, under the shell's. Its
          # "Plugins" section goes: the shell has no plugins yet, so all
          # it said was "Loaded plugins: 0" (upstream's own note there:
          # "Plugin support is not wired up yet; always 0 for now"), as
          # the window's Plugins page did before it was taken out.
          substituteInPlace modules/nexus/pages/AboutPage.qml \
            --replace-fail 'import qs.utils' 'import qs.utils
          import qs.components.effects' \
            --replace-fail 'AnimatedLogo {' 'ColouredIcon {
                              source: SysInfo.osLogo
                              implicitSize: 112
                              colour: Colours.palette.m3primary' \
            --replace-fail 'text: "Caelestia"' 'text: "SuccubiOS"' \
            --replace-fail 'text: CUtils.version ? `v''${CUtils.version}` : "…"' 'text: "v${succubiosVersion}"' \
            --replace-fail 'value: CUtils.version || "…"' 'value: ${shellVersionQml}
                  }

                  InfoRow {
                      label: "SuccubiOS"
                      value: "${succubiosVersion}"' \
            --replace-fail '        // Plugins
                  SectionHeader {
                      text: Tr.tr("Plugins")
                  }

                  InfoRow {
                      first: true
                      last: true
                      label: Tr.tr("Loaded plugins")
                      value: root.pluginCount.toString()
                  }
          ' "" \
            --replace-fail '    // Plugin support is not wired up yet; always 0 for now
              readonly property int pluginCount: 0

          ' ""

          # The shell's pickers (the profile picture, a wallpaper from a
          # file) open the system's file picker, the one every app opens,
          # in place of the shell's own file browser. The file has to be
          # there to be replaced: under another name, the shell would go
          # back to its own without a word.
          test -f components/filedialog/FileDialog.qml
          cp ${./caelestia-file-dialog/FileDialog.qml} components/filedialog/FileDialog.qml
          substituteInPlace components/filedialog/FileDialog.qml \
            --replace-fail '@zenity@' '${pkgs.zenity}/bin/zenity'

          # The utilities panel gets a toggle for the mouse's acceleration,
          # to the left of game mode's: on is "flat" (the pointer follows
          # the mouse evenly, what most games are played with), off is
          # "adaptive" (it goes further on a fast move). The choice is
          # `succubi-pointer`'s (home/pointer.nix), which the shell reaches
          # through a service of its own, and applies at once.
          #
          # It isn't one of the shell's own toggles, which shell.json
          # lists: it's put into that list as the panel reads it, before
          # game mode's place there (a list without one: at the end), so
          # it's there whatever the list says and with a shell.json from
          # before it.
          cp ${./caelestia-pointer/SuccubiPointer.qml} services/SuccubiPointer.qml
          substituteInPlace modules/utilities/cards/Toggles.qml \
            --replace-fail '        return Config.utilities.quickToggles.values.filter(item => {' '        const listed = Config.utilities.quickToggles.values;
                            const pointer = {
                                id: "pointerAccel",
                                enabled: true
                            };
                            const all = [];
                            let placed = false;
                            for (let i = 0; i < listed.length; i++) {
                                if (!placed && listed[i].id === "gameMode") {
                                    all.push(pointer);
                                    placed = true;
                                }
                                all.push(listed[i]);
                            }
                            if (!placed)
                                all.push(pointer);

                            return all.filter(item => {' \
            --replace-fail '                DelegateChoice {
                              roleValue: "gameMode"' '                DelegateChoice {
                              roleValue: "pointerAccel"
                              delegate: Toggle {
                                  icon: "mouse"
                                  checked: SuccubiPointer.flat
                                  onClicked: SuccubiPointer.toggle()
                              }
                          }
                          DelegateChoice {
                              roleValue: "gameMode"'

          # The settings window's "This computer" page (who uses the
          # machine: name, time zone, language, SSH keys, and whether it's
          # set up as a low-end PC), first under System, and after it
          # "Modules" (the ones the machine can leave out, each with a
          # switch), before Updates. The window finds a page's content by
          # its place in the list, so both lists get them at the same
          # place.
          # Windows that lie over each other (home/windows): the switch, last
          # in Wallpaper & style; the minimised windows' icons, under the
          # bar's workspaces; and what Alt+Tab is at. The keys that go
          # through the special workspaces pass by the hidden ones, where
          # minimised windows are.
          cp ${./caelestia-windows/SuccubiWindows.qml} services/SuccubiWindows.qml
          cp ${./caelestia-windows/MinimisedWindows.qml} modules/bar/components/MinimisedWindows.qml
          cp ${./caelestia-windows/WindowSwitcher.qml} modules/WindowSwitcher.qml
          cp ${./caelestia-windows/WindowIcon.qml} modules/WindowIcon.qml
          cp ${./caelestia-windows/SnapPreview.qml} modules/SnapPreview.qml
          # The panels at the sides open for a pointer that comes there, but
          # not for one that brings a window: not until it has left again.
          substituteInPlace modules/drawers/Interactions.qml \
            --replace-fail 'import qs.components.controls' 'import qs.components.controls
          import qs.services' \
            --replace-fail '    property point dragStart' '    property bool broughtWindow
              property point dragStart' \
            --replace-fail '        if (!containsMouse) {' '        if (!containsMouse) {
                      broughtWindow = false;' \
            --replace-fail '        if (popouts.isDetached)
                      return;' '        if (SuccubiWindows.dragging)
                      broughtWindow = true;
                  if (popouts.isDetached || broughtWindow)
                      return;'
          substituteInPlace services/Hypr.qml \
            --replace-fail 'workspaces.values.filter(w => isSpecialWorkspace(w) && w.lastIpcObject.windows > 0)' 'workspaces.values.filter(w => isSpecialWorkspace(w) && w.lastIpcObject.windows > 0 && !w.name.startsWith("special:minimised-"))'
          substituteInPlace shell.qml \
            --replace-fail 'import qs.services' 'import qs.services
          import qs.modules' \
            --replace-fail '    AreaPicker {}' '    AreaPicker {}
              WindowSwitcher {}
              SnapPreview {}'
          substituteInPlace modules/bar/Bar.qml \
            --replace-fail '                    Workspaces {
                                  objectName: "taskbarWorkspaces"
                                  screen: root.screen
                                  fullscreen: root.fullscreen
                              }' '                    ColumnLayout {
                                  spacing: Tokens.spacing.medium

                                  Workspaces {
                                      Layout.alignment: Qt.AlignHCenter
                                      objectName: "taskbarWorkspaces"
                                      screen: root.screen
                                      fullscreen: root.fullscreen
                                  }

                                  MinimisedWindows {
                                      Layout.alignment: Qt.AlignHCenter
                                  }
                              }'
          substituteInPlace modules/nexus/pages/WallpaperAndStyle.qml \
            --replace-fail '            last: true
                      text: Tr.tr("Dark theme")
                      checked: !Colours.light
                      onToggled: Colours.setMode(checked ? "dark" : "light")
                  }' '            last: true
                      text: Tr.tr("Dark theme")
                      checked: !Colours.light
                      onToggled: Colours.setMode(checked ? "dark" : "light")
                  }

                  DescribedSwitchRow {
                      first: true
                      last: true
                      disabled: !SuccubiWindows.loaded || SuccubiWindows.busy
                      text: "Overlapping windows"
                      subtext: "As on Windows: they lie over each other instead of sharing the screen, with minimise, maximise and close at the top right"
                      checked: SuccubiWindows.layout === "floating"
                      onToggled: wanted => SuccubiWindows.set(wanted ? "floating" : "tiles")
                  }'

          # The dashboard's AI tab, after Weather: talking to Claude and
          # Gemini, their limits, and what was said before
          # (apps/voice-assistant, docs/voice-assistant.md). Not there on
          # a machine without `voice-assistant`.
          cp ${./caelestia-voice/SuccubiVoice.qml} services/SuccubiVoice.qml
          cp ${./caelestia-voice/VoiceTab.qml} modules/dashboard/VoiceTab.qml
          mkdir modules/dashboard/voice
          cp ${./caelestia-voice/VoiceIcon.qml} modules/dashboard/voice/VoiceIcon.qml
          cp ${./caelestia-voice/VoiceCard.qml} modules/dashboard/voice/VoiceCard.qml
          cp ${./caelestia-voice/VoiceHistory.qml} modules/dashboard/voice/VoiceHistory.qml
          cp ${./caelestia-voice/VoiceField.qml} modules/dashboard/voice/VoiceField.qml
          cp ${./caelestia-voice/VoiceAction.qml} modules/dashboard/voice/VoiceAction.qml
          cp ${./caelestia-voice/VoiceRequest.qml} modules/dashboard/voice/VoiceRequest.qml
          cp ${./caelestia-voice/VoiceRecording.qml} modules/dashboard/voice/VoiceRecording.qml
          # The dashboard has no use for the keyboard anywhere else, and
          # closes as the pointer leaves it. While something is typed in
          # that tab it gets the keyboard, as the launcher does, and stays;
          # a click outside of it still closes it.
          substituteInPlace modules/drawers/ContentWindow.qml \
            --replace-fail 'keyboardFocus: screenState.launcher || screenState.session ?' 'keyboardFocus: screenState.launcher || screenState.session || (screenState.dashboard && SuccubiVoice.typing) ?' \
            --replace-fail '            if (!conf.dashboard.showOnHover && s.dashboard' '            if (s.dashboard && SuccubiVoice.typing)
                          return true;
                      if (!conf.dashboard.showOnHover && s.dashboard'
          substituteInPlace modules/drawers/Interactions.qml \
            --replace-fail '            if (!dashboardShortcutActive)
                          screenState.dashboard = false;' '            if (!dashboardShortcutActive && !SuccubiVoice.typing)
                          screenState.dashboard = false;' \
            --replace-fail 'screenState.dashboard = showDashboard;' 'screenState.dashboard = showDashboard || (screenState.dashboard && SuccubiVoice.typing !== "");'
          substituteInPlace modules/dashboard/Content.qml \
            --replace-fail 'import qs.components.filedialog' 'import qs.components.filedialog
          import qs.services' \
            --replace-fail '                enabled: Config.dashboard.showWeather
                      }' '                enabled: Config.dashboard.showWeather
                      },
                      {
                          component: voiceComponent,
                          iconName: "auto_awesome",
                          text: "AI",
                          enabled: SuccubiVoice.available
                      }' \
            --replace-fail '            Component {
                          id: weatherComponent' '            Component {
                          id: voiceComponent

                          VoiceTab {}
                      }

                      Component {
                          id: weatherComponent'

          # The settings window's Fun page: the looks that are only looks,
          # the shell's own and the windows' (`succubi-effects`,
          # home/effects.nix). First of the shell's group and not up with
          # Wallpaper & style: the bar's popouts open the pages before it
          # by their place in the list.
          cp ${./caelestia-fun/SuccubiEffects.qml} services/SuccubiEffects.qml
          cp ${./caelestia-fun/ChoiceRow.qml} modules/nexus/common/ChoiceRow.qml
          cp ${./caelestia-fun/FunPage.qml} modules/nexus/pages/FunPage.qml
          cp ${./caelestia-fun/WallpaperTransitionPage.qml} modules/nexus/pages/WallpaperTransitionPage.qml
          substituteInPlace modules/nexus/PageRegistry.qml \
            --replace-fail '        // Shell' '        // Shell
                  {
                      label: "Fun",
                      icon: "celebration",
                      description: "${if lowMemory then "Not on a low-end PC" else "Clock, music bars, glow, transitions"}",
                      disabled: ${lib.boolToString lowMemory},
                      category: "shell"
                  },'
          # A page can be there and closed: Fun is on a low-end PC, where
          # game mode, always on, holds all of it off.
          substituteInPlace modules/nexus/navpane/NavLocations.qml \
            --replace-fail '                Layout.fillWidth: true
                          Layout.topMargin: index !== 0' '                opacity: modelData.disabled ? 0.45 : 1

                          Layout.fillWidth: true
                          Layout.topMargin: index !== 0' \
            --replace-fail 'id: stateLayer' 'id: stateLayer

                              disabled: item.modelData.disabled ?? false'
          substituteInPlace modules/nexus/PageCompRegistry.qml \
            --replace-fail '        // Shell' '        // Shell
                  Component {
                      // Fun
                      StackPage {
                          Component {
                              FunPage {}
                          }
                          Component {
                              WallpaperTransitionPage {}
                          }
                      }
                  },'

          # Its Display page: the screens' settings, through
          # `succubi-display` (home/display). Upstream has a place for one,
          # commented out, before pages the bar opens by their number:
          # this one is the first of the system's group.
          cp ${./caelestia-display/SuccubiDisplay.qml} services/SuccubiDisplay.qml
          cp ${./caelestia-display/ScreenMap.qml} modules/nexus/common/ScreenMap.qml
          cp ${./caelestia-display/DisplayPage.qml} modules/nexus/pages/DisplayPage.qml
          # A long drop-down stays inside the window: a screen has more
          # resolutions than fit under their row, and the last ones were
          # past the window's edge.
          substituteInPlace components/controls/Menu.qml \
            --replace-fail 'return item.mapToItem(root.parent, 0, off).y + root.marginY;' \
              'return Math.max(0, Math.min(root.parent.height - height, item.mapToItem(root.parent, 0, off).y + root.marginY));'

          cp ${./caelestia-settings/SuccubiSettings.qml} services/SuccubiSettings.qml
          cp ${./caelestia-settings/DescribedSwitchRow.qml} modules/nexus/common/DescribedSwitchRow.qml
          cp ${./caelestia-settings/ThisComputerPage.qml} modules/nexus/pages/ThisComputerPage.qml
          cp ${./caelestia-settings/ModulesPage.qml} modules/nexus/pages/ModulesPage.qml
          substituteInPlace modules/nexus/PageRegistry.qml \
            --replace-fail '        // System' '        // System
                  {
                      label: "Display",
                      icon: "monitor",
                      description: "Resolution, refresh rate, scale, position",
                      category: "system"
                  },
                  {
                      label: "This computer",
                      icon: "computer",
                      description: "User, time zone, low-end PC, remote access",
                      category: "system"
                  },
                  {
                      label: "Modules",
                      icon: "extension",
                      description: "What this computer has installed",
                      category: "system"
                  },'
          substituteInPlace modules/nexus/PageCompRegistry.qml \
            --replace-fail '        // System' '        // System
                  Component {
                      // Display
                      StackPage {
                          Component {
                              DisplayPage {}
                          }
                      }
                  },
                  Component {
                      // This computer
                      StackPage {
                          Component {
                              ThisComputerPage {}
                          }
                      }
                  },
                  Component {
                      // Modules
                      StackPage {
                          Component {
                              ModulesPage {}
                          }
                      }
                  },'
          substituteInPlace modules/bar/components/StatusIcons.qml \
            --replace-fail '        }
              }

              component EntryWrapper: Item {' '        }

                  SystemHealthStatus {
                      Layout.alignment: Qt.AlignHCenter
                      Layout.topMargin: root.lastPresent >= 0 ? root.spacing : 0
                      colour: root.colour
                  }

                  SuccubiUpdatesStatus {
                      Layout.alignment: Qt.AlignHCenter
                      Layout.topMargin: root.lastPresent >= 0 || SystemHealth.available ? root.spacing - badgeOverhang : 0
                      colour: root.colour
                  }
              }

              component EntryWrapper: Item {'
          substituteInPlace modules/bar/popouts/Content.qml \
            --replace-fail '            sourceComponent: LockStatus {}
                  }' '            sourceComponent: LockStatus {}
                  }

                  Popout {
                      name: "succubiupdates"
                      sourceComponent: SuccubiUpdatesPopout {}
                  }

                  Popout {
                      name: "systemhealth"
                      sourceComponent: SystemHealthPopout {}
                  }'
        '' + lib.optionalString lowMemory ''

          # Low memory: one render thread for all of the shell's windows
          # (about seven: the bar, the wallpaper, and invisible ones that
          # reserve the screen's edges) instead of one each, with its own
          # GPU context. That's 7 threads and about
          # 10 MB less. The usual cost, less smooth animations, doesn't
          # apply, since animations are off there (lowMemoryCaelestiaSettings
          # below). A default, so QSG_RENDER_LOOP in the environment still
          # wins.
          substituteInPlace shell.qml \
            --replace-fail '//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded' '//@ pragma DefaultEnv QSG_RENDER_LOOP=basic'

          # Low memory: game mode is on, and stays on. What it turns off in
          # Hyprland is already off in the config here (home/hyprland.nix),
          # but the shell only knew by its two settings below
          # (lowMemoryCaelestiaSettings), which a shell.json that already
          # had them keeps as they were, and whatever else asks whether
          # game mode is on was told no. Now it's told yes: the daemon
          # turns game mode on when it finds it off, at the start and when
          # something turns it off (`caelestia shell gameMode disable`),
          # and applies it without the toast that says so at every login.
          substituteInPlace daemons/GameMode.qml \
            --replace-fail 'function syncState(enableDisable: bool): void {' 'function syncState(enableDisable: bool): void {
                  if (RuntimeState.gameMode)
                      root.applyGameMode();
                  else
                      RuntimeState.gameMode = true;
                  return;
          '

          # So there is nothing to switch: its toggle is left out of the
          # utilities panel, whatever the list of toggles says, and the
          # settings window loses the two switches about it (whether that
          # toggle is shown, and the toast for a change that never comes).
          substituteInPlace modules/utilities/cards/Toggles.qml \
            --replace-fail 'if (item.id === "vpn")' 'if (item.id === "gameMode")
                          return false;

                      if (item.id === "vpn")'
          substituteInPlace modules/nexus/pages/panels/UtilitiesPanel.qml \
            --replace-fail 'subtext: Tr.tr("Toggle game mode")' 'subtext: Tr.tr("Toggle game mode")
                      visible: false'
          substituteInPlace modules/nexus/pages/services/NotificationsPage.qml \
            --replace-fail 'text: Tr.tr("Game mode changes")' 'text: Tr.tr("Game mode changes")
                      visible: false'
        '';
      });

      # The module's `settings` option (shell.json) is deliberately unused —
      # see seedCaelestiaShellConfig below.

      # cli.json. The app modules add to this too: theme.enableDiscord and
      # toggles.communication (apps/vesktop.nix), theme.enableChromium
      # (apps/helium.nix).
      cli.settings = {
        theme = {
          enableTerm = true;
          enableHypr = true;
          enableFuzzel = true;
          enableBtop = true;
          enableGtk = true;
          enableQt = true;
          enableZed = false;  # Zed isn't installed
          enableSpicetify = false;  # nor is Spotify
          iconTheme = "Papirus-Dark";
          iconThemeLight = "Papirus-Light";
          iconThemeDark = "Papirus-Dark";

          postHook = lib.concatMapStringsSep " " (hook: "${hook} &") config.caelestia.postHooks;
        };

        # The dots hardcode `foot` for the floating btop scratchpad
        # (Super + sysmon key). The dots' functions.lua merges this over its
        # defaults (load_toggle_config()/merge()), so overriding `command`
        # swaps in kitty with the same class/title/fish invocation.
        toggles.sysmon.btop = {
          command = [ "kitty" "--class" "btop" "-T" "btop" "fish" "-C" "exec btop" ];
        };

        # The dots' music toggle (Super+M) starts Spotify through spicetify
        # by default, and neither is installed. Disabled, it only shows and
        # hides the music scratchpad.
        toggles.music.spotify.enable = false;
      };
    };

    # Wallpaper folder for the `caelestia` CLI and the shell's picker. Both
    # already default to this; it's set so every piece agrees explicitly.
    # Also set from Hyprland (home/hyprland.nix), since session variables
    # may not be loaded when Hyprland starts the shell.
    home.sessionVariables.CAELESTIA_WALLPAPERS_DIR = "${config.home.homeDirectory}/Pictures/Wallpapers";

    # caelestia recolours the Papirus folder icons on every scheme change,
    # but only in a writable copy of the theme — never the one in the Nix
    # store. This copies the theme into ~/.local/share/icons once, then
    # leaves it alone so papirus-folders' edits survive rebuilds.
    home.activation.seedPapirusIcons = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      dest="$HOME/.local/share/icons"
      if [ ! -d "$dest/Papirus" ]; then
        $DRY_RUN_CMD mkdir -p "$dest"
        for variant in Papirus Papirus-Dark Papirus-Light; do
          $DRY_RUN_CMD cp -r --no-preserve=mode "${pkgs.papirus-icon-theme}/share/icons/$variant" "$dest/$variant"
          $DRY_RUN_CMD chmod -R u+w "$dest/$variant"
        done
      fi
    '';

    # The shell's settings GUI writes its changes back to shell.json, so the
    # file has to be writable. The module's `settings` option would make it
    # a read-only symlink into the store, and every save (and every rebuild's
    # reload) failed with a "Failed to save config" toast. Instead, it's
    # seeded once from caelestiaShellSettings and then owned by the shell.
    #
    # Trade-off: changes to caelestiaShellSettings aren't picked up by
    # themselves — `rm ~/.config/caelestia/shell.json` and rebuild to reseed.
    home.activation.seedCaelestiaShellConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      dest="$HOME/.config/caelestia/shell.json"
      if [ ! -e "$dest" ]; then
        $DRY_RUN_CMD mkdir -p "$(dirname "$dest")"
        $DRY_RUN_CMD cp --no-preserve=mode "${caelestiaShellSettingsFile}" "$dest"
        $DRY_RUN_CMD chmod u+w "$dest"
        # The windows' effects a new install starts with, only next to a
        # new shell.json: a machine from before them keeps its looks.
        effects="''${XDG_STATE_HOME:-$HOME/.local/state}/succubios/effects"
        if [ ! -e "$effects" ]; then
          $DRY_RUN_CMD mkdir -p "$effects"
          $DRY_RUN_CMD cp --no-preserve=mode ${pkgs.linkFarm "starting-effects" (lib.mapAttrs pkgs.writeText startingEffects)}/* "$effects/"
        fi
      fi
    '';

    # The shell's GIFs (./caelestia-gifs/): linked into ~/.local/share/caelestia/gifs/
    # and wired into shell.json on every activation, so they're there whatever a
    # machine's shell.json already holds. Anything else chosen in the shell's
    # settings GUI stays untouched.
    xdg.dataFile = {
      "caelestia/gifs/session.gif".source = ./caelestia-gifs/session.gif;
      "caelestia/gifs/media.gif".source = ./caelestia-gifs/media.gif;
    };

    home.activation.caelestiaShellGifs = lib.hm.dag.entryAfter [ "seedCaelestiaShellConfig" ] ''
      dest="$HOME/.config/caelestia/shell.json"
      if [ -f "$dest" ]; then
        tmp=$(mktemp "$dest.XXXXXX")
        if ${pkgs.jq}/bin/jq -c --arg dir "${shellGifsDir}" --arg legacy "${legacyShellGifsDir}" '
            def setGif(path; name; speedPath; speed):
              if getpath(path) == null or getpath(path) == "\($dir)/\(name)" or getpath(path) == "\($legacy)/\(name)" then
                setpath(path; "\($dir)/\(name)")
                | (if getpath(speedPath) == null then setpath(speedPath; speed) else . end)
              else . end;
            setGif(["paths", "sessionGif"]; "session.gif"; ["general", "sessionGifSpeed"]; 1)
            | setGif(["paths", "mediaGif"]; "media.gif"; ["general", "mediaGifSpeedAdjustment"]; 120)
          ' "$dest" > "$tmp" \
          && ! ${pkgs.jq}/bin/jq -e --slurpfile new "$tmp" '. == $new[0]' "$dest" > /dev/null; then
          $DRY_RUN_CMD mv "$tmp" "$dest"
        fi
        rm -f "$tmp"
      fi
    '';

    # bar.workspaces.showUnoccupied = false (see caelestiaShellSettings) for
    # shell.json files seeded before it was added. Only when it isn't set
    # yet, so a later choice in the shell's settings GUI stays.
    home.activation.caelestiaHideEmptyWorkspaces = lib.hm.dag.entryAfter [ "seedCaelestiaShellConfig" ] ''
      dest="$HOME/.config/caelestia/shell.json"
      if [ -f "$dest" ] && ! ${pkgs.jq}/bin/jq -e '.bar.workspaces | has("showUnoccupied")' "$dest" > /dev/null 2>&1; then
        tmp=$(mktemp "$dest.XXXXXX")
        if ${pkgs.jq}/bin/jq -c '.bar.workspaces.showUnoccupied = false' "$dest" > "$tmp"; then
          $DRY_RUN_CMD mv "$tmp" "$dest"
        fi
        rm -f "$tmp"
      fi
    '';

    # Low memory (lowMemory in the machine's variables.nix):
    #
    # - border.rounding = 0: there are no window gaps (home/hyprland.nix),
    #   so windows reach the shell's screen border and its rounded inner
    #   corners (25 px by default) cover the corners of the windows there.
    #   Square corners instead, and with them the panels that hang from
    #   the border (the patch to ContentWindow.qml above).
    # - appearance.anim.durations.scale = 0: the shell's animations off.
    #   Every duration is multiplied by it, so panels and popouts appear at
    #   once, and looping ones (loading spinners) stop instead of redrawing
    #   every frame: with a pulsing icon showing, the shell
    #   goes from 11% of a core to 0% on a slow machine. Hyprland's
    #   own animations are already off (home/hyprland.nix).
    #
    # shell.json is only seeded once, so these keys are added to the
    # existing file, each only when it isn't there: a value set later from
    # the shell's settings stays. The shell reloads the file when it
    # changes.
    home.activation.lowMemoryCaelestiaSettings = lib.mkIf lowMemory (lib.hm.dag.entryAfter [ "seedCaelestiaShellConfig" ] ''
      dest="$HOME/.config/caelestia/shell.json"
      if [ -f "$dest" ]; then
        tmp="$(mktemp "$dest.XXXXXX")"
        if ${pkgs.jq}/bin/jq -c '
            def default(path; value): if getpath(path) == null then setpath(path; value) else . end;
            default(["border", "rounding"]; 0)
            | default(["appearance", "anim", "durations", "scale"]; 0)
          ' "$dest" > "$tmp" \
          && ! ${pkgs.jq}/bin/jq -e --slurpfile new "$tmp" '. == $new[0]' "$dest" >/dev/null; then
          $DRY_RUN_CMD mv "$tmp" "$dest"
        fi
        rm -f "$tmp"
      fi
    '');

    # Low memory: GTK's animations setting off for good, as game mode
    # turns it off elsewhere (gtkAnimationsKey above): Zen and other apps
    # that follow it cut their animations, like Hyprland and the shell
    # here.
    dconf.settings = lib.mkIf lowMemory {
      "org/gnome/desktop/interface".enable-animations = false;
    };

    # The CLI only renders ~/.config/caelestia/templates on a scheme change,
    # so a new or edited template would do nothing until the next wallpaper
    # change. This renders them once per activation from the current scheme,
    # using the CLI's own apply_user_templates() — the same output as a
    # scheme change, without re-applying everything else. Runs after
    # linkGeneration, once the template symlinks are in place. Non-fatal: if
    # a CLI update moves these functions, the next scheme change still
    # renders everything.
    home.activation.renderCaelestiaTemplates = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      if [ -f "${config.xdg.stateHome}/caelestia/scheme.json" ]; then
        $DRY_RUN_CMD ${caelestiaCliPython} -c 'from caelestia.utils.scheme import get_scheme; from caelestia.utils.theme import apply_user_templates; s = get_scheme(); apply_user_templates(s.colours, s.mode)' \
          || echo "renderCaelestiaTemplates: rendering failed; templates render on the next scheme change instead" >&2
      fi
    '';

    # Thunar's style is rendered by the CLI only on a scheme change too, so
    # a fix to its template (caelestiaCli above) would wait for the next
    # wallpaper. Rendered here the same way the CLI does, into the GTK
    # folders that already have one (none when the CLI's GTK theming is
    # off).
    home.activation.renderCaelestiaThunarStyle = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      if [ -f "${config.xdg.stateHome}/caelestia/scheme.json" ]; then
        $DRY_RUN_CMD ${caelestiaCliPython} -c '
      from caelestia.utils import theme
      from caelestia.utils.scheme import get_scheme
      css = theme.gen_replace(get_scheme().colours, theme.templates_dir / "thunar.css", hash=True)
      for version in ("gtk-3.0", "gtk-4.0"):
          dest = theme.config_dir / version / "thunar.css"
          if dest.exists():
              theme.atomic_write(dest, css)
      ' || echo "renderCaelestiaThunarStyle: rendering failed; Thunar's style renders on the next scheme change instead" >&2
      fi
    '';

    home.packages = with pkgs; [
      # Theming targets. adw-gtk3 is the GTK3 theme whose named colours
      # caelestia's generated gtk.css overrides — without it there's
      # nothing for that CSS to restyle.
      adw-gtk3            # GTK3 theme restyled by caelestia's gtk.css
      papirus-icon-theme  # icon theme (theme.iconTheme above)
      papirus-folders     # recolours Papirus folders (see desktop/caelestia.nix)

      # Tools the shell and CLI call directly.
      playerctl            # media control, for the bar/OSD media widgets
      brightnessctl        # backlight control, for the brightness OSD
      grim                 # screen capture, for `caelestia screenshot` and grimblast
      slurp                # region selection for screenshots
      cliphist             # clipboard history picker
      wl-clipboard         # wl-copy/wl-paste
      libnotify            # notify-send
      app2unit             # launches toggled apps
      gpu-screen-recorder  # backs `caelestia record` (no password: desktop/caelestia.nix)
    ];
  };
}
