{ config, pkgs, lib, username, ... }:

# PipeWire Soundpad (PWSP), a soundboard: plays sound files into a virtual
# microphone ("PWSP Virtual Mic") and on the speakers at the same time,
# with a volume for each. See docs/soundpad.md.
#
# Three programs (soundpad/package.nix):
#  - `pwsp-daemon` does the playing and owns the virtual microphone. It
#    runs for the whole session, below.
#  - `pwsp-gui`, "PWSP Soundpad" in the launcher, is the window: the
#    folders of sounds, the volumes, which real microphone is mixed in.
#  - `pwsp-cli` does the same from a command, which is what a key bind
#    runs: `pwsp-cli action play <file>`, `pwsp-cli action stop`.
#
# The hotkeys set in the window (its Hotkeys page) are Hyprland binds
# here, below: PWSP's own way is to read every keyboard itself.
#
# The virtual microphone is one more input: the default input stays what
# it was.
let
  pwsp = pkgs.callPackage ./soundpad/package.nix { };

  # The window's Hotkeys page, through Hyprland.
  #
  # PWSP's daemon reads its hotkeys straight from the keyboards
  # (/dev/input), which takes the user in the `input` group, and that
  # group lets every program the user runs read everything typed, in any
  # window. So that listener is taken out (soundpad/package.nix) and the
  # chords the page saves (~/.config/pwsp/hotkeys.json) become Hyprland
  # binds instead: Hyprland already has the keyboard.
  #
  #   pwsp-hotkeys binds        one line per chord with a sound on it:
  #                             the keys as Hyprland names them, a tab,
  #                             the chord as PWSP wrote it
  #   pwsp-hotkeys play CHORD   plays every slot on that chord, as the
  #                             daemon's listener did
  #   pwsp-hotkeys watch        stays, and has Hyprland make the binds
  #                             again after every save of the page's
  #                             (pwsp-hotkeys.service, below)
  #
  # Only chords of the shape the window records are bound (modifiers, then
  # a letter, a digit or an F key): the chord ends up in a command line.
  #
  # `pwsp-cli` is whichever one is in its PATH, which the bind below
  # gives it: with PWSP among its own inputs, its tests (tests/scripts.nix)
  # would have to build the soundboard first.
  hotkeys = pkgs.writeShellApplication {
    name = "pwsp-hotkeys";
    runtimeInputs = [ pkgs.jq pkgs.findutils pkgs.coreutils pkgs.inotify-tools ];
    text = ''
      file="''${XDG_CONFIG_HOME:-$HOME/.config}/pwsp/hotkeys.json"

      case "''${1-}" in
        binds)
          # No hotkey set yet, or the file caught half written: no binds.
          [ -r "$file" ] || exit 0
          jq -r '
            [.slots[]? | .key_chord | strings] | unique[]
            | select(test("^((Ctrl|Alt|Shift|Super)\\+)+([A-Z0-9]|F[0-9]{1,2})$"))
            | "\(split("+") | map(ascii_upcase) | join(" + "))\t\(.)"
          ' "$file" 2>/dev/null || true
          ;;
        play)
          chord="''${2:?play takes a chord, as hotkeys.json has it}"
          [ -r "$file" ] || exit 0
          # Slot names are free text: one per argument, never through a
          # shell.
          jq -j --arg chord "$chord" '
            .slots[]? | select(.key_chord == $chord) | .slot | strings | . + "\u0000"
          ' "$file" | xargs -0 -r -n 1 pwsp-cli action play-hotkey --
          ;;
        watch)
          # The folder and not the file, which isn't there until the
          # first hotkey is set.
          mkdir -p "''${file%/*}"
          # Once before the first save: one made between Hyprland
          # reading its config and this starting is bound too.
          systemctl --user start pwsp-hotkeys.service || true
          inotifywait --monitor --format %f \
              --event close_write --event moved_to --event create --event delete \
              "''${file%/*}" |
            while read -r _; do
              # A save is several events: one run for those already here.
              while read -r -t 0.2 _; do :; done
              # Waits for the run to end. A save made meanwhile is the
              # next line here, and so the next run: none is missed.
              systemctl --user start pwsp-hotkeys.service || true
            done
          ;;
        *)
          echo "usage: pwsp-hotkeys binds | play CHORD | watch" >&2
          exit 64
          ;;
      esac
    '';
  };
in
{
  home-manager.users.${username} = {
    home.packages = [ pwsp ];

    # "PWSP Soundpad" in the launcher, without upstream's parentheses
    # (home/apps/launcher-entry.nix; vesktop.nix there says how it works).
    xdg.dataFile."applications/pwsp-gui.desktop".source = import ../home/apps/launcher-entry.nix {
      inherit pkgs;
      package = pwsp;
      name = "pwsp-gui";
      from.name = "PWSP (Soundpad)";
      to.name = "PWSP Soundpad";
    };

    # Appended to home/hyprland.nix's hypr-user.lua (`text` merges as lines).
    xdg.configFile."caelestia/hypr-user.lua".text = lib.mkAfter ''

      -- The soundboard's hotkeys (desktop/soundpad.nix): each chord set
      -- on its window's Hotkeys page is a bind that plays its sounds.
      -- non_consuming: the key still reaches the window in front, as it
      -- does with PWSP's own listener, so a game keeps the key it's
      -- holding. Run at every (re)load of this config, which starts with
      -- no binds, and again by pwsp-hotkeys.service whenever the page
      -- saves, which first takes back the binds it made the time before.
      succubios_soundpad_binds = {}
      function succubios_soundpad_hotkeys()
        for _, bind in ipairs(succubios_soundpad_binds) do
          pcall(function() bind:unbind() end)
        end
        succubios_soundpad_binds = {}
        local chords = io.popen("${hotkeys}/bin/pwsp-hotkeys binds")
        if not chords then return end
        for line in chords:lines() do
          local keys, chord = line:match("^([%w +]+)\t([%w+]+)$")
          if keys then
            local ok, bind = pcall(hl.bind, keys,
              hl.dsp.exec_cmd("PATH=${pwsp}/bin:$PATH ${hotkeys}/bin/pwsp-hotkeys play " .. chord), { non_consuming = true })
            if ok then table.insert(succubios_soundpad_binds, bind) end
          end
        end
        chords:close()
      end
      succubios_soundpad_hotkeys()
    '';
  };

  # For its tests to get at (tests/scripts.nix).
  system.build.soundpadHotkeys = hotkeys;

  # The binds follow the Hotkeys page: after every save in PWSP's config
  # folder, Hyprland makes them again from hotkeys.json (the function
  # above).
  #
  # A program that stays and reads every save, and not a systemd path
  # unit: that one doesn't watch while its service runs, so of two saves
  # one right after the other (a sound, then its key) the second was
  # missed, and the key did nothing until something else was saved.
  systemd.user.services.pwsp-hotkeys-watch = {
    description = "Watch the soundboard's hotkeys";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${hotkeys}/bin/pwsp-hotkeys watch";
      # The folder was deleted: watch the new one.
      Restart = "always";
      RestartSec = 3;
    };
  };
  systemd.user.services.pwsp-hotkeys = {
    description = "Bind the soundboard's hotkeys in Hyprland";
    # Hyprland's session puts this in the user's systemd environment.
    unitConfig.ConditionEnvironment = "HYPRLAND_INSTANCE_SIGNATURE";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = ''${config.programs.hyprland.package}/bin/hyprctl eval "succubios_soundpad_hotkeys()"'';
    };
  };

  # The daemon, as upstream's own unit runs it (their file starts
  # /usr/bin/pwsp-daemon, which isn't there on NixOS). While it's stopped
  # the virtual microphone doesn't exist, and the window and `pwsp-cli`
  # wait for it.
  #
  # After WirePlumber as well as PipeWire: the daemon connects its player
  # to the virtual microphone and the speakers by itself, and looks for
  # the speakers among the devices WirePlumber has brought up.
  #
  # It doesn't read the keyboards for hotkeys: those are Hyprland binds
  # (above).
  systemd.user.services.pwsp-daemon = {
    description = "PipeWire Soundpad daemon";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    requires = [ "pipewire.service" ];
    after = [ "pipewire.service" "wireplumber.service" ];

    serviceConfig = {
      ExecStart = "${pwsp}/bin/pwsp-daemon";
      Restart = "on-failure";
      RestartSec = 3;
    };
  };
}
