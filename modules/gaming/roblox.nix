{ pkgs, username, robloxFpsCap, ... }:

# Roblox through Sober, which runs the Android build of Roblox natively on
# Linux. Installed through desktop/flatpak.nix; Sober is also why Flatpaks
# update daily and on every boot there (it won't launch on a stale build).
let
  # --- Frame rate cap ---
  # Roblox caps at 60 FPS unless told otherwise, and its own "Maximum Frame
  # Rate" setting only offers 60, 120, 144 and 240. This is the cap used
  # while that setting is on Default (robloxFpsCap, variables.nix).
  fpsCap = robloxFpsCap;

  # Where Roblox saves its in-game settings, relative to the home folder.
  # The cap is FramerateCap in there, -1 meaning Default. (The FPS fast flag,
  # DFIntTaskSchedulerTargetFps in Sober's config.json, stopped working with
  # Roblox's fast flag whitelist; this is the way left, from Sober issue
  # #800.)
  settingsFile = ".var/app/org.vinegarhq.Sober/data/sober/appData/GlobalBasicSettings_13.xml";

  # Roblox reads the file when it starts and writes it back when a setting
  # changes and when it closes, so the file can't be a managed one. This
  # only swaps the Default for fpsCap, leaving a rate picked in Roblox's
  # settings alone.
  applyFpsCap = pkgs.writeShellScript "roblox-fps-cap" ''
    file="$HOME/${settingsFile}"
    if ${pkgs.gnugrep}/bin/grep -qs '<int name="FramerateCap">-1</int>' "$file"; then
      ${pkgs.gnused}/bin/sed -i \
        's|<int name="FramerateCap">-1</int>|<int name="FramerateCap">${toString fpsCap}</int>|' \
        "$file"
    fi
  '';
in
{
  services.flatpak.packages = [
    "org.vinegarhq.Sober"
  ];

  services.flatpak.overrides = {
    "org.vinegarhq.Sober" = {
      Context = {
        # Raw input device access, e.g. for game controllers.
        devices = [ "input" ];
        # The PipeWire socket, so Sober's audio (SDL3, built with only its
        # PipeWire and ALSA backends) talks to PipeWire directly. Flathub's
        # Sober only gets the PulseAudio socket, so SDL fell back to ALSA,
        # which inside the Flatpak goes through ALSA's PulseAudio plugin and
        # then pipewire-pulse. Over that path the voice-chat microphone chops
        # and cuts out for other players (Sober issue #1703 is the same
        # symptom and fix).
        #
        # The other two are Discord's socket, where its Flatpak has it and
        # where any other (Vesktop) does, for the game being played to show
        # on Discord. That's off in Sober's settings to start with; switched
        # on without these, Sober stops at a "Permission Update Required"
        # window that asks for exactly them.
        filesystems = [
          "xdg-run/pipewire-0"
          "xdg-run/app/com.discordapp.Discord:create"
          "xdg-run/discord-ipc-0"
        ];
      };
      Environment = {
        # Use the PipeWire backend, falling back to ALSA if it ever fails to
        # start, so a broken PipeWire connection can't silence the game.
        SDL_AUDIO_DRIVER = "pipewire,alsa";
      };
    };
  };

  home-manager.users.${username} = {
    # "Roblox" in the launcher instead of "Sober", from ~/.local/share, which
    # comes before the Flatpak's entry. Same file name, so whatever starts it
    # by that (roblox: links) still does. The rest is the Flatpak's entry as
    # it is; it isn't there while building, so it can't be copied from.
    #
    # The icon is the Roblox app's own (roblox.svg, drawn after the one in its
    # APK). It takes the place of Sober's, under the same name, so everything
    # that asks for that one gets it: the anti-AFK toggle (crossmacro.nix), in
    # the launcher and in its notifications.
    xdg.dataFile = {
      "icons/hicolor/scalable/apps/org.vinegarhq.Sober.svg".source = ./roblox.svg;

      "applications/org.vinegarhq.Sober.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=Roblox
        GenericName=Roblox Player
        Comment=Play, chat & explore on Roblox
        Icon=org.vinegarhq.Sober
        Keywords=roblox;sober;vinegar;game;gaming;social;experience;launcher;
        MimeType=x-scheme-handler/roblox;x-scheme-handler/roblox-player;
        Categories=GNOME;GTK;Game;
        Terminal=false
        PrefersNonDefaultGPU=true
        SingleMainWindow=true
        Exec=flatpak run --branch=stable --arch=x86_64 --command=sober --file-forwarding org.vinegarhq.Sober -- @@u %u @@
        Actions=open-settings;
        X-Flatpak=org.vinegarhq.Sober

        [Desktop Action open-settings]
        Name=Settings
        Exec=flatpak run --branch=stable --arch=x86_64 --command=sober org.vinegarhq.Sober config
      '';
    };

    # Runs applyFpsCap every time Roblox saves its settings, so the cap is
    # back in place before the next launch, and once at login for a file
    # that was already there. Roblox only picks it up when it starts.
    systemd.user.paths.roblox-fps-cap = {
      Unit.Description = "Watch Roblox's settings file for the frame rate cap";
      Path.PathChanged = "%h/${settingsFile}";
      Install.WantedBy = [ "paths.target" ];
    };

    systemd.user.services.roblox-fps-cap = {
      Unit.Description = "Set Roblox's default frame rate cap to ${toString fpsCap} FPS";
      Service = {
        Type = "oneshot";
        ExecStart = "${applyFpsCap}";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
