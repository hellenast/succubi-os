{ lib, pkgs, inputs, isLaptop, lowMemory, keyboardLayout, keyboardVariant, keyboardModel, monitors, cursorTheme, cursorSize, defaultWallpaper, ... }:

# Hyprland's user config: the caelestia dots' config as the base,
# SuccubiOS's overrides on top (hypr-user.lua), and the screenshot scripts bound there.
# Hyprland itself and the login flow are system-level, in
# desktop/session.nix.
let
  dots = inputs.caelestia-dots-src;

  # SuccubiOS's own wallpaper (system/branding/wallpaper.nix), in the
  # wallpapers folder under this name. What a new install starts on, and
  # so what its first colour scheme is made from, unless its config repo
  # names a wallpaper of its own (defaultWallpaper, variables.nix); and
  # then still what it starts on until that one is there.
  ownWallpaper = "succubios.png";
  wallpaper = import ../system/branding/wallpaper.nix { inherit pkgs; };

  # What picks it, at every login: ./first-wallpaper.nix.
  firstWallpaper = import ./first-wallpaper.nix { inherit pkgs; own = ownWallpaper; };

  # The screens' settings picked in the settings window: ./display.
  display = import ./display { inherit pkgs; };

  # Whether the pointer speeds up with the mouse or follows it evenly,
  # which the shell's utilities panel has a toggle for: ./pointer.nix.
  pointer = import ./pointer.nix { inherit pkgs; };

  # The windows' effects picked on the shell's Fun page: ./effects.nix.
  effects = import ./effects.nix { inherit pkgs; };

  # Tiles, or windows that lie over each other: ./windows.
  windows = import ./windows { inherit pkgs; };

  # The dots' Hyprland config, with two patches.
  #
  # rules.lua: Vesktop is dropped from the "communication_app" tag, whose
  # rule sends those windows to a special, screen-covering workspace.
  # Vesktop should tile like a normal window. (Discord/Equibop keep the tag,
  # and WhatsApp has its own untouched entry.)
  #
  # It has to be patched at the source because the workspace is decided
  # when the window is created: removing the tag from hypr-user.lua, which
  # loads later, does clear the tag but not the workspace. And it has to be
  # a patched copy of the whole tree because a separate xdg.configFile entry
  # for just rules.lua loses to the recursive "hypr" entry's own symlink.
  #
  # A targeted string replace rather than a vendored copy of rules.lua, so
  # upstream changes to the rest of the file still come through.
  #
  # execs.lua: the polkit agent, which shows the password prompt for
  # anything that needs admin rights (GNOME Disks, NetworkManager,
  # virt-manager, ...), is started from Arch's /usr/lib path, which doesn't
  # exist here. Without it no prompt ever appeared and those actions just
  # failed as "not authorized". Pointed at the Nix store instead; it then
  # runs as a Hyprland child like the shell, with the session's Wayland
  # environment. --replace-fail so an upstream change to that line breaks
  # the build instead of silently dropping the agent again. It's started
  # through polkitAgent, below.
  #
  # polkitAgent: the agent's password window is GTK3, and GTK reads the
  # theme (caelestia sets adw-gtk3 or adw-gtk3-dark, and its colours, on
  # every scheme change) through GSettings, which needs the settings
  # schemas. Apps from nixpkgs get them added by a wrapper; this one has
  # none, so GSettings found "No schemas installed", GTK fell back to its
  # light default and the prompt was a white window. The schemas of GNOME's
  # desktop settings and of GTK itself are added here. (Reading the actual
  # values also takes the dconf module in GIO_EXTRA_MODULES, which the
  # session already has.)
  polkitAgent = pkgs.writeShellScript "polkit-gnome-authentication-agent-1" ''
    export XDG_DATA_DIRS="${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}:${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"
    exec ${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1 "$@"
  '';

  hyprDotsPatched = pkgs.runCommand "hypr-dots-patched" { } ''
    cp -r --no-preserve=mode ${dots}/hypr $out
    cp ${
      pkgs.writeText "rules.lua" (
        builtins.replaceStrings
          [ ''"discord|equibop|vesktop"'' ]
          [ ''"discord|equibop"'' ]
          (builtins.readFile "${dots}/hypr/hyprland/rules.lua")
      )
    } $out/hyprland/rules.lua
    substituteInPlace $out/hyprland/execs.lua \
      --replace-fail /usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1 \
        ${polkitAgent}
  '';

  # The keyboard (hosts/<name>/variables.nix): layout and variant, plus the
  # model when there is one. Joined with the indentation of the input block
  # they go into, below.
  keyboardSettings = lib.concatStringsSep "\n    " (
    [ ''kb_layout = "${keyboardLayout}",'' ''kb_variant = "${keyboardVariant}",'' ]
    ++ lib.optional (keyboardModel != "") ''kb_model = "${keyboardModel}",''
  );

  # One hl.monitor() per entry in the machine's monitors. scale is a number
  # or "auto" (default 1); transform is optional.
  monitorRules = lib.removeSuffix "\n" (lib.concatMapStrings (monitor: let
    scale = monitor.scale or 1;
  in ''
    hl.monitor({
      output = "${monitor.output}",
      mode = "${monitor.mode}",
      position = "${monitor.position}",
      scale = ${if builtins.isString scale then ''"${scale}"'' else toString scale},
    ${lib.optionalString (monitor ? transform) "  transform = ${toString monitor.transform},\n"}})
  '') monitors);
in
{
  xdg.configFile."hypr" = {
    source = hyprDotsPatched;
    recursive = true;
  };

  # No hypridle config: idle, lock and screen-off are handled by
  # caelestia-shell itself (daemons/IdleMonitors.qml, and its session
  # manager listening to logind), and nothing in the dots runs hypridle.

  # The overrides. caelestia's Hyprland config loads this file last, for
  # exactly this purpose, and `caelestia update` never overwrites it.
  #
  # This is the Lua config format (Hyprland 0.55+). If the dots ever go back
  # to hyprlang, the equivalent is caelestia/hypr-user.conf, e.g.:
  #   input {
  #       kb_layout  = us
  #       kb_variant = intl
  #   }
  xdg.configFile."caelestia/hypr-user.lua".text = ''
    hl.config({
      input = {
        ${keyboardSettings}
      },
      -- Variable refresh rate (FreeSync / G-Sync Compatible) on fullscreen
      -- windows only, so a game below the screen's rate (with its VSync
      -- off) shows each frame as it comes, without tearing or VSync's
      -- judder. On the desktop the rate stays fixed, since some screens
      -- flicker when it changes. Only screens that support it change
      -- anything; on the rest it stays off.
      misc = {
        vrr = 2,
      },
      -- A screen that can do HDR stays as it is when a window goes
      -- fullscreen. Hyprland would offer that window HDR, and every app
      -- built on Chromium (VSCodium, Beeper) takes it, for a plain page:
      -- the whole screen changed over, in 8 bits, with a warning that it
      -- isn't in 10-bit mode.
      render = {
        cm_auto_hdr = 0,
      },
    })

    -- Environment for everything Hyprland starts, including the caelestia
    -- shell. Set here because greetd execs Hyprland without a login shell,
    -- so home-manager's session variables may not be loaded yet.
    --
    -- Cursor theme for Wayland/hyprcursor clients (home.pointerCursor
    -- covers GTK/X11). The theme has a hyprcursor version, drawn from SVGs
    -- at whatever size each monitor needs (cursorPackage in
    -- home/default.nix); Hyprland and apps using hyprcursor read the
    -- HYPRCURSOR_ pair, the rest the XCURSOR_ one.
    hl.env("XCURSOR_THEME", "${cursorTheme}")
    hl.env("XCURSOR_SIZE", "${toString cursorSize}")
    hl.env("HYPRCURSOR_THEME", "${cursorTheme}")
    hl.env("HYPRCURSOR_SIZE", "${toString cursorSize}")

    -- The pointer's acceleration (home/pointer.nix): "adaptive", where a
    -- fast move of the mouse takes the pointer further, or "flat", the
    -- one the user picked last with the utilities panel's toggle. Run at
    -- every (re)load of this config, and by `succubi-pointer set`.
    function succubios_pointer()
      local profile = "adaptive"
      local saved = io.popen("${pointer}/bin/succubi-pointer get")
      if saved then
        if saved:read("l") == "flat" then profile = "flat" end
        saved:close()
      end
      hl.config({ input = { accel_profile = profile } })
    end
    succubios_pointer()
    -- The touchpads keep theirs: a device's own setting comes before the
    -- one above.
    local succubios_touchpads = io.popen("${pointer}/bin/succubi-pointer touchpads")
    if succubios_touchpads then
      for name in succubios_touchpads:lines() do
        pcall(hl.device, { name = name, accel_profile = "adaptive" })
      end
      succubios_touchpads:close()
    end

  '' + lib.optionalString (!lowMemory) ''
    -- The windows' effects (home/effects.nix), as picked on the settings
    -- window's Fun page: `succubi-effects set` has this config read
    -- again. What isn't picked stays as the dots have it. (A low-end PC
    -- has none of this.)
    local succubios_effects = {}
    local succubios_saved = io.popen("${effects}/bin/succubi-effects get")
    if succubios_saved then
      for line in succubios_saved:lines() do
        local name, value = line:match("^(%S+) (%S+)$")
        if name then succubios_effects[name] = value end
      end
      succubios_saved:close()
    end
    do
      local vars = require("variables")
      local scheme = require("scheme.current")
      -- Hyprland's own glow is drawn inside the window's edge. Around it,
      -- it's the shadow: wider, and in the scheme's colour instead of
      -- nearly none.
      if succubios_effects.glow == "inside" then
        hl.config({ decoration = { glow = {
          enabled = true,
          range = 20,
          color = "rgba(" .. scheme.primary .. "66)",
          color_inactive = "rgba(00000000)",
        } } })
      elseif succubios_effects.glow == "around" then
        hl.config({ decoration = { shadow = {
          enabled = true,
          range = 30,
          render_power = 3,
          color = "rgba(" .. scheme.primary .. "99)",
          color_inactive = vars.shadowColour,
        } } })
      end
      if succubios_effects.border == "gradient" then
        hl.config({ general = {
          border_size = 3,
          col = { active_border = {
            colors = { "rgba(" .. scheme.primary .. "ff)", "rgba(" .. scheme.tertiary .. "ff)" },
            angle = 45,
          } },
        } })
      end
      if succubios_effects.inactive == "dimmed" then
        hl.config({ decoration = { dim_inactive = true, dim_strength = 0.25 } })
      elseif succubios_effects.inactive == "see-through" then
        -- The dots' own rule for every window, with a second number: the
        -- windows not in use. Those they keep opaque stay opaque.
        hl.window_rule({ match = { fullscreen = false }, opacity = vars.windowOpacity .. " override 0.8 override" })
      end
      -- Gentle is Hyprland's own strength; jelly swings further, and for
      -- longer.
      if succubios_effects.wobble == "gentle" then
        hl.config({ decoration = { wobble = { enabled = true } } })
      elseif succubios_effects.wobble == "jelly" then
        hl.config({ decoration = { wobble = { enabled = true, stiffness = 80, damping = 5, intensity = 0.9 } } })
      end
      if succubios_effects["motion-blur"] == "on" then
        hl.config({ decoration = { motion_blur = { enabled = true } } })
      end
    end

  '' + ''
    -- Tiles, or windows that lie over each other with a title bar each
    -- (home/windows), as picked in the settings window. The title bars'
    -- plugin is only loaded with the latter. By this name for the title
    -- bars' buttons and the shell, which call it.
    do
      local layout = "tiles"
      local saved = io.popen("${windows.command}/bin/succubi-windows get")
      if saved then
        layout = saved:read("l") or layout
        saved:close()
      end
      succubi_windows = dofile("${./windows/windows.lua}")({
        floating = layout == "floating",
        plugin = "${windows.titleBars}/lib/libhyprbars.so",
      })
    end

    -- Wallpaper folder (see home/caelestia.nix).
    hl.env("CAELESTIA_WALLPAPERS_DIR", os.getenv("HOME") .. "/Pictures/Wallpapers")

    -- Read by papirus-folders when caelestia runs it through sudo as root
    -- to recolour folders, so it finds the user's icon theme instead of root's.
    -- The sudo side (env_keep) is in desktop/caelestia.nix.
    hl.env("USER_HOME", os.getenv("HOME"))

    -- Monitor layout, from the machine's monitors (hosts/<name>/variables.nix).
    -- Without this, Hyprland picks its own defaults whenever outputs
    -- re-enumerate (e.g. after the screen turns off), reverting the refresh
    -- rate or swapping sides. Outputs not listed, like a laptop's external
    -- monitor, get the dots' catch-all rule: preferred mode, placed
    -- automatically.
    ${monitorRules}
    -- And what the user picked on the settings window's Display page
    -- (home/display), which comes before it.
    succubi_display = dofile("${./display/display.lua}")("${display}/bin/succubi-display")

    -- No lock screen on session start: greetd logs in automatically, and
    -- the LUKS passphrase at boot already gates access.
    hl.on("hyprland.start", function()
      -- The dots' execs.lua runs `hyprctl setcursor sweet-cursors 24` on
      -- start — a theme that isn't installed, and a hardcoded call no env
      -- var overrides. This file's handler runs after it, and the last
      -- setcursor wins. The sleep is slack, since exec_cmd doesn't block.
      hl.exec_cmd("sleep 1 && hyprctl setcursor ${cursorTheme} ${toString cursorSize} "
        .. "&& gsettings set org.gnome.desktop.interface cursor-theme ${cursorTheme} "
        .. "&& gsettings set org.gnome.desktop.interface cursor-size ${toString cursorSize}")

      -- A fresh install has no wallpaper chosen, and so no colour scheme:
      -- the first start picks one (succubi-first-wallpaper, above), and
      -- `caelestia wallpaper` makes the scheme from it and themes
      -- everything. Once there is a choice, it's left alone.
      hl.exec_cmd("${firstWallpaper}/bin/succubi-first-wallpaper")
    end)

    -- Screenshots. The dots bind Print (and Super+Shift+S,
    -- Super+Shift+Alt+S) to `caelestia screenshot`, which only keeps the
    -- file if "Save" is clicked on its notification (otherwise it stays in
    -- ~/.cache). Replaced with scripts that always save to
    -- ~/Pictures/Screenshots:
    --   Print         -> freeze the screen, select a region, annotate in
    --                    Drawing, then save + copy + notify
    --   Shift + Print -> full screen, saved + copied + notified at once
    --
    -- hl.unbind matches by key combo only, so it must run before binding
    -- the same keys again, or it would remove the new binds too.
    hl.unbind("Print")
    hl.unbind("SUPER + SHIFT + S")
    hl.unbind("SUPER + SHIFT + ALT + S")
    hl.bind("Print", hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/screenshot-region.sh"))
    hl.bind("SHIFT + Print", hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/screenshot-full.sh"))

    -- Terminal: kitty instead of the dots' foot. The dots' Super+T bind
    -- captured vars.terminal when it was created, so changing the variable
    -- now wouldn't affect it — it has to be unbound and bound again.
    hl.unbind("SUPER + T")
    hl.bind("SUPER + T", hl.dsp.exec_cmd("kitty"))

    -- The volume mixer: the dots' Ctrl+Alt+V runs pwvucontrol by name,
    -- which nothing here puts on the PATH. Bound again, to the one in
    -- the Nix store.
    hl.unbind("CTRL + ALT + V")
    hl.bind("CTRL + ALT + V", hl.dsp.exec_cmd("${pkgs.pwvucontrol}/bin/pwvucontrol"))

    -- The colour picker (Super+Shift+C), the same way: the dots run
    -- hyprpicker by name. -a copies the colour picked.
    hl.unbind("SUPER + SHIFT + C")
    hl.bind("SUPER + SHIFT + C", hl.dsp.exec_cmd("${pkgs.hyprpicker}/bin/hyprpicker -a"))

    -- The dots' Ctrl+Shift+Alt+V types the newest clipboard entry with
    -- ydotool, which needs its daemon and access to /dev/uinput; neither
    -- is set up here, so the key did nothing but keep apps from seeing
    -- it. Unbound: Super+V picks from the clipboard's history instead.
    hl.unbind("CTRL + SHIFT + ALT + V")

    -- kitty is deliberately not tagged "+opaque" (see home/terminal.nix).
    -- Drawing isn't tagged "+float" either: only the screenshot-annotation
    -- window should float, and a class rule can't tell it apart, so
    -- screenshot-region.sh floats just the window it opens.
  '' + lib.optionalString lowMemory ''

    -- Low memory (lowMemory in the machine's variables.nix): the shell's
    -- game mode, all the time. Game mode sets these options at runtime
    -- (utilities.gameMode.options in the shell's config); here they're the
    -- config itself. No window, workspace or layer animations, and tearing
    -- allowed, so games (the dots tag them `immediate`) skip vsync's wait
    -- for lower latency. Blur, shadows, gaps and rounding are off too,
    -- through hypr-vars.lua. The shell's game mode itself is always on
    -- here too, and can't be turned off (home/caelestia.nix).
    hl.config({
      animations = {
        enabled = false,
      },
      general = {
        allow_tearing = true,
      },
    })
  '';

  # hypr-vars.lua is the dots' own file for overriding their variables, read
  # before their config uses them.
  #
  # Laptops: the dots' sleep bind (Super+Shift+L) and four-finger swipe down
  # run `systemctl suspend-then-hibernate`, which fails without hibernation
  # (system/power.nix) — plain suspend instead. (On a desktop, which never
  # sleeps, the dots' default stays.)
  #
  # Low memory: what the shell's game mode turns off (see hypr-user.lua
  # above). Blur and shadows are drawn into extra framebuffers every frame,
  # and on integrated graphics those come out of the same RAM; rounded
  # corners are one more shader pass per window. No gaps either, game
  # mode's other change, including the dots' wider ones around a window
  # alone on its workspace, which game mode leaves in place.
  #
  # Without blur, the dots' 0.95 opacity on every window shows the
  # wallpaper sharply through text, so windows are opaque instead.
  xdg.configFile."caelestia/hypr-vars.lua" = lib.mkIf (isLaptop || lowMemory) {
    text = ''
      return {
      ${lib.optionalString isLaptop ''
        sleepGestureCmd = "systemctl suspend",
      ''}${lib.optionalString lowMemory ''
        blurEnabled = false,
        shadowEnabled = false,
        windowRounding = 0,
        windowGapsIn = 0,
        windowGapsOut = 0,
        singleWindowGapsOut = 0,
        windowOpacity = 1.0,
      ''}}
    '';
  };

  # --- Screenshot scripts (bound above) ---

  # The wallpaper the first start picks, above: SuccubiOS's own is always
  # there, for a machine that names another to start on until it has it.
  home.file."Pictures/Wallpapers/${ownWallpaper}".source = wallpaper;
  # The one this machine names, for the pick to read (first-wallpaper.nix
  # says why it isn't written into the script).
  xdg.configFile."succubios/default-wallpaper".text = defaultWallpaper;

  home.packages = [
    firstWallpaper
    pointer
    effects
    display
    windows.command
    pkgs.grimblast  # freeze-then-select screenshots (via hyprpicker)
    # Drawing, used for annotation, is installed in home/apps/media.nix.
  ];

  home.file.".local/bin/screenshot-full.sh" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -euo pipefail
      mkdir -p "$HOME/Pictures/Screenshots"
      file="$HOME/Pictures/Screenshots/Screenshot_$(date +%Y-%m-%d_%H-%M-%S).png"
      grimblast save screen "$file" >/dev/null
      wl-copy < "$file"
      notify-send -i "$file" "Screenshot saved" "$file"
    '';
  };

  home.file.".local/bin/screenshot-region.sh" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -euo pipefail
      mkdir -p "$HOME/Pictures/Screenshots"
      file="$HOME/Pictures/Screenshots/Screenshot_$(date +%Y-%m-%d_%H-%M-%S).png"
      # --freeze shows a still image of the screen while selecting, so
      # nothing moves mid-drag. Pressing Escape exits non-zero, which ends
      # the script here (set -e).
      grimblast --freeze save area "$file" >/dev/null

      # Open Drawing floating, for this one window only (a class rule would
      # float every Drawing window). Under the Lua config, the old
      # `hyprctl dispatch exec "[float] ..."` syntax silently fails; calling
      # exec_cmd with its rules parameter through `hyprctl eval` works.
      # exec_cmd doesn't wait, so wait for Drawing to start, then to exit,
      # before copying and notifying.
      hyprctl eval "hl.dispatch(hl.dsp.exec_cmd('drawing $file', { float = true }))"
      for _ in $(seq 1 50); do
        pgrep -f "$file" >/dev/null 2>&1 && break
        sleep 0.1
      done
      while pgrep -f "$file" >/dev/null 2>&1; do
        sleep 0.5
      done

      [ -f "$file" ] && wl-copy < "$file" && notify-send -i "$file" "Screenshot saved" "$file"
    '';
  };
}
