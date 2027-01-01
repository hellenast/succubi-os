# Gaming

Modules: `modules/gaming/`. The Steam client's caelestia theme is covered in [theming.md](theming.md#steam-gamingsteamnix).

## GameMode (`steam.nix`)

- Every game Steam starts gets it, with nothing in its launch options. Steam doesn't ask GameMode for anything by itself, and Proton games never do, so a user service, `steam-gamemode`, does: Steam starts every game under a process of its own (`reaper`), and within a few seconds the service hands everything under it to GameMode. The install scripts Steam runs before a game's first launch are left alone. GameMode lets go when the game exits.
- To check, with a game running: `gamemoded -s` says "gamemode is active", and `journalctl --user -u steam-gamemode` lists the processes it registered.
- Anything outside Steam starts with `gamemoderun <command>`.
- The user is in the `gamemode` group: GameMode's changes made as root (the CPU governor, the kernel's split-lock setting) are only allowed without a password for that group. On a machine that just got this, it takes a logout to apply.

## ntsync (`steam.nix`)

- The kernel's `ntsync` module is loaded at boot: Windows' locks and events done by the kernel itself, which Proton uses by itself when `/dev/ntsync` exists (checked with Proton Experimental 11.0; an older Proton that doesn't know it stays on fsync). Nothing to set per game.
- To check: `ls /dev/ntsync`, and while a game runs, `ls -l /proc/$(pgrep -n wineserver)/fd | grep ntsync`.
- If a game misbehaves with it, `PROTON_NO_NTSYNC=1 %command%` in its launch options puts that game back on fsync.

## MangoHud (`steam.nix`)

An overlay over the game with the frame rate, the frame times and their graph, the GPU's and CPU's load and temperature, and the video memory and RAM in use.

- It's in every game Steam starts, hidden until you ask: **Super+H** shows it, and hides it again. Nothing to set per game. Steam has to have been started since this was deployed; in a game from before, Super+H says so in a notification, as it does with no game running.
- Super+H is a Hyprland bind, so the game doesn't see the key. It runs `mangohud-toggle`, which takes the `no_display` line out of `~/.config/MangoHud/MangoHud.conf` or puts it back; MangoHud reads that file again whenever it changes. Every login and deploy writes the file anew, hidden.
- MangoHud's own shortcuts are turned off: it reads keys without taking them, so they'd reach the game as well, and its defaults are Shift with F1 to F4 and F9 to F12.
- To keep it out of one game: `DISABLE_MANGOHUD=1 %command%` in that game's launch options.
- This way covers Vulkan, which is every Proton game. A native OpenGL game needs `mangohud %command%` in its launch options, and anything outside Steam starts with `mangohud <command>`; Super+H works on those too.
- What it shows is `mangohudConf` in `steam.nix`.

## Variable refresh rate (`home/hyprland.nix`)

- On for fullscreen windows, on screens that support it (FreeSync, G-Sync Compatible): the screen shows each frame when the game has it, so a game running below the screen's rate neither tears nor stutters the way it does waiting for VSync. A screen without it is left as it is, and the desktop keeps a fixed rate, since some screens flicker when theirs changes.
- In the game: VSync off, and a frame limit a little below the screen's rate.
- To check, with the game fullscreen: `hyprctl monitors | grep vrr` says `vrr: true`.
- To try another value without deploying: `hyprctl eval 'hl.config({ misc = { vrr = 0 } })'` (0 off, 1 always, 2 fullscreen only). `hyprctl keyword` doesn't work with the Lua config.

## The shell's game mode (`home/caelestia.nix`)

- The game mode toggle in the shell's utilities panel (or `caelestia shell ipc gameMode toggle`) turns off what the desktop spends on looks: Hyprland's animations, blur, shadows, gaps and rounded corners, and it allows tearing. Here it also makes windows opaque (kitty's background too), removes the gaps around a window that's alone on its workspace, squares the frame around the screen (which upstream means to, and doesn't) and with it the panels that hang from it (the launcher, the dashboard, the bar's popouts) and the messages in the corner, while what's inside them stays round (that costs next to nothing to draw, where the outer corners do), and turns off the shell's own animations, every one of them, as `lowMemory` does (the lengths they all take read 0 while it's on, whatever animation speed the shell's settings have, which it leaves alone): drawers, popouts, menus, lists, switches and the lock screen change at once, without the slight stretch the shell gives a panel that moves, and hides the power menu's and media player's GIFs. It also tells apps to cut theirs (GTK's animations setting, which apps take as a request for reduced motion): Zen does, live, and turns them back on when game mode goes off.
- Everything on the settings window's Fun page ([theming.md](theming.md#the-fun-page-homecaelestia-fun)) is off while it's on: the clock and the music bars on the desktop, wallpaper transitions, the windows' effects, the panels' wobble, the song's name and the lock screen's wallpaper. A video wallpaper stands still. What was picked comes back with game mode off.
- The shell's lists (the launcher's results, the notifications) put their lines in place at once while it's on, with no transition: one that takes no time could leave a line of an earlier search drawn over another.
- What's drawn only for its looks is left out: the shadows around the panels, the faded ends of lists, the glow around the cover art and the lyrics. What moves without end stands still: the turning cover art, waves, spinners, the network graph, the bars that follow the music. The lock screen's background is one colour instead of the screen, blurred.
- What that saves is measured in a VM by `nix build .#checks.x86_64-linux.game-mode-performance -L`, as the processor time the shell and Hyprland take to open and close the dashboard 16 times (a VM draws with the processor). When it was written: about 42 s with game mode off, 3.4 s with it on and the corners kept round, and 2.8 s with them square. Round corners cost the shell half as much again (1.5 s instead of 0.9): the frame and the panels are then one shape whose edge is worked out pixel by pixel, where square ones are plain rectangles. With nothing changing on the screen, all three take next to nothing.
- Turning it off reloads Hyprland's config, which puts everything back.
- It stays on through a deploy that restarts the bar, and is off after a new login.
- On a machine with `lowMemory` all of this is on all the time ([machines.md](machines.md)): game mode is on from the start and can't be turned off. Its toggle isn't in the utilities panel, and `caelestia shell ipc gameMode disable` or `toggle` leaves it on.

## The mouse's acceleration (`home/pointer.nix`)

- The mouse toggle in the shell's utilities panel, to the left of game mode's, picks how the pointer follows the mouse. Off is **adaptive**, what a new install has: a fast move takes the pointer further than a slow one of the same length. On is **flat**: the same distance at any speed, what most games are played with.
- It applies at once, with no deploy, and it's remembered: the choice is the user's (`~/.local/state/succubios/pointer-accel`), read again at every login and every reload of Hyprland's config.
- Touchpads stay adaptive either way. A flat touchpad takes several strokes to cross the screen.
- From a terminal: `succubi-pointer get`, `succubi-pointer set flat` (or `adaptive`), `succubi-pointer toggle`. Over SSH or on a console it's saved for the next login.
- It's there on a machine with `lowMemory` too, which has no toggle for game mode.

## NVIDIA (`system/gpu.nix`)

- Where NVIDIA is the only GPU, everything already runs on it: nothing to set per game. On a machine with NVIDIA next to integrated graphics, games run on the integrated GPU unless offloaded: set a Steam game's launch options to `nvidia-offload %command%` (GameMode comes by itself, above), and start anything else with `nvidia-offload <command>`. See [machines.md](machines.md#nvidia).

## Heroic (`heroic.nix`)

Heroic Games Launcher: the Epic Games, GOG and Amazon Prime Gaming libraries, and any other Windows game added by hand (**Add Game**).

- The module installs the launcher only. Signing in to each store (**Log in**, in the sidebar) and installing games happen inside it.
- Windows games need a Wine or Proton build, and Heroic fetches its own: with none around, its first start downloads one by itself (the latest Proton-CachyOS, as of Heroic 2.22), and **Wine Manager** in the sidebar has the others, GE-Proton among them. They go in `~/.config/heroic/tools`, where ProtonPlus (below) puts Heroic's too. It also offers the builds in Steam's `compatibilitytools.d`; Valve's own Proton only with **Allow using Valve Proton builds to run games** on, in **Settings → Advanced**.
- Games go in `~/Games/Library/Heroic`, which the snapshots of `/home` leave out ([snapshots.md](snapshots.md#games-and-caches-are-left-out)), and each one's Wine prefix, with its saves, under `~/Games/Heroic/Prefixes`. Heroic's settings and sign-ins are in `~/.config/heroic`.
- GameMode isn't on by itself here: `steam-gamemode` only knows the games Steam starts. Turn on **Use GameMode** once, in **Settings → Game Defaults → Other**, and every game installed after that gets it; a game already installed has the same switch in its own settings (the game's page).
- MangoHud is a switch in the same place (**Enable MangoHud**). It reads the same settings as in Steam's games, so the overlay starts hidden and **Super+H** shows it.
- Gamescope has its own tab in a game's settings.
- Without `steam.nix`, Heroic still works, but those GameMode and MangoHud switches have nothing behind them.
- Its colours are the caelestia scheme's, as of the last time it was started ([theming.md](theming.md#heroic-gamingheroicnix)).

## ProtonPlus (`protonplus.nix`)

The Proton and Wine builds from outside Valve (GE-Proton, Proton-CachyOS and others), downloaded and removed from one window, for Steam and for Heroic. It lists the launchers it finds, and what each one has installed.

- Steam's go in `~/.local/share/Steam/compatibilitytools.d`. Steam only reads that folder when it starts: restart it, then choose the build for a game (its **Properties → Compatibility**) or for every game (**Settings → Compatibility**).
- Heroic's go in `~/.config/heroic/tools`, the folder its own Wine Manager uses, so each shows what the other installed. Heroic lists the ones installed for Steam as well.
- None of them is part of the system: `deploy` and the weekly input bump don't update one, and a new GE-Proton is a download in ProtonPlus. Each version is a folder of its own, and a game set to one stays on it.

## Minecraft Java Edition (`minecraft.nix`)

- `prismlauncher` installs the launcher only. Signing in with a Microsoft account and creating/configuring instances (vanilla or modded, version + mod loader) happen inside it on first use.
- Instance data (worlds, mods, settings) lives in `~/.local/share/PrismLauncher` — covered by backing up `/home`.

## Minecraft Bedrock Edition (`minecraft.nix`)

[bedrock-on-linux](https://github.com/Wyze3306/BedrockOnLinux) runs the real Windows GDK build of Bedrock under steam-run/Proton, with native Xbox sign-in — no Android layer, no custom linker, just Proton as for any other Windows game. It ships no game files, so setup is interactive:

1. Launch **Minecraft Bedrock** from the app menu (it's `bedrock-on-linux`).
2. Sign into a Microsoft account that owns Minecraft — twice: once for the Store download, once for Xbox Live (Friends/Realms/Marketplace). Achievements show in-game but don't unlock (a limitation of the tool).
3. The first run downloads the game from Microsoft under that account.

- If something breaks later (a Windows-side update, a crash), `bedrock-on-linux repair` rebuilds the Proton environment without touching worlds. Try that before reinstalling.
- `bedrock-on-linux doctor` runs a diagnostic if setup or launch fails.
- Data (Proton prefix, game, worlds, Xbox sign-in) lives in `~/.local/share/bedrock-on-linux` — covered by backing up `/home`.

### What didn't work

Two other ways that don't work, in case either is fixed upstream:
- **mcpelauncher-ui-qt** (reimplements Android's dynamic linker to run Bedrock's native libraries on Linux): every Bedrock version tested segfaulted. Its custom symbol resolver lacks libc symbols current Bedrock builds call (`pthread_sigmask` — present in glibc itself per `nm`/`readelf`, so the gap is in mcpelauncher's shim).
- **Waydroid** ([virtualisation.md](virtualisation.md#waydroid-waydroidnix)): the container runs fine, but Bedrock crashes instantly with SIGSEGV in `libpairipcore.so`, Mojang's anti-tamper library, which appears to refuse to run in Waydroid's userdebug/test-keys LineageOS build. The same on a from-scratch reinstall (new UID, new package path, same crash). Matches the open upstream report [waydroid/waydroid#2143](https://github.com/waydroid/waydroid/issues/2143), so it isn't specific to one GPU vendor.

## Roblox (`roblox.nix`)

- Sober is called **Roblox** in the launcher, with its icon. It installs from Flathub and updates daily and on every boot. Sign into Roblox inside Sober on first launch.
- Sober gets the PipeWire socket and `SDL_AUDIO_DRIVER=pipewire,alsa`, so its audio talks to PipeWire directly. Without them, voice chat's microphone can chop and cut out for other players while the same microphone is clean in other apps. Override changes only apply to a freshly started Sober, so quit it completely and reopen it after a deploy. To check which path it uses, look for Sober in `wpctl status` or `pw-top` while voice chat is unmuted: a node named `sober` (or similar) is the PipeWire path, `ALSA plug-in [sober]` is the old ALSA/PulseAudio path.
- To show the game you're playing on Discord, switch on Discord Rich Presence in Sober's settings (right-click Roblox in the app launcher, or `flatpak run org.vinegarhq.Sober config`). It's off to start with. The permissions it needs are already given; if Sober still opens a "Permission Update Required" window, compare the command it shows with `flatpak info --show-permissions org.vinegarhq.Sober`: an update may have started asking for more, which goes in `roblox.nix`.
- **The frame rate cap is 240 FPS** instead of Roblox's 60, as long as "Maximum Frame Rate" in Roblox's settings is on Default. Picking a rate there (60, 120, 144 or 240) still works and is kept; going back to Default gives 240 again. Shift+F5 in a game shows the FPS counter.
  - The number is `robloxFpsCap`, which a config repo's `variables.nix` can set to a screen's own refresh rate ([machines.md](machines.md#the-machines-variables)).
  - Roblox only reads the cap when it starts, so a change to `robloxFpsCap`, or going back to Default in the menu, shows after closing Roblox and opening it again. On a fresh install that means the second launch: the first one creates Roblox's settings file.
  - It works by rewriting `FramerateCap` in `~/.var/app/org.vinegarhq.Sober/data/sober/appData/GlobalBasicSettings_13.xml` whenever Roblox saves it with the default (`-1`): the `roblox-fps-cap` user path unit and service. `journalctl --user -u roblox-fps-cap` shows its runs. If the cap is back at 60 after a Roblox update, check that file still has a `FramerateCap` line.

## CrossMacro and Roblox anti-AFK (`crossmacro.nix`)

[CrossMacro](https://github.com/alper-han/CrossMacro) is a GUI macro recorder/player and autoclicker that works on Wayland: record mouse/keyboard input or build a macro in its editor, then replay it with loops, delays, global hotkeys or a schedule. Open it from the app launcher ("CrossMacro").

- **Log out and back in (or reboot) after the first deploy.** Input goes through `crossmacro.service`, a daemon only `crossmacro` group members can use, and the group only applies to new logins. `crossmacro doctor --verbose` shows what's working if input doesn't.
- Macros, settings, hotkeys and schedules made in the app are its own (in `~/.config/crossmacro`), not managed by Nix.
- Its default global hotkeys while it's open are F8 (record), F9 (play) and F10 (pause). F9 is also Roblox's developer console, so change them in its Settings if that gets in the way.
- Like any Wayland input tool, it sends input to whichever window is focused.

### Roblox anti-AFK

Only on a machine with Roblox (`roblox.nix`). Roblox disconnects players after 20 minutes without input. **Super+Alt+A** (or "Roblox Anti-AFK" in the launcher) turns on a loop that presses Space (a jump) every 2 minutes; press it again to turn it off. A notification confirms each change.

- It only presses the key while Roblox is the focused window and the screen isn't locked, so it never types into another app. **Leave Roblox focused** when going AFK.
- The simulated key counts as activity, so the screen won't lock or turn off while it's running with Roblox focused. (A lock screen would take the keyboard away from Roblox.)
- It turns itself off when Roblox closes, or if CrossMacro can't send input (the notification says why; usually the log-out step above).
- The key and interval are `antiAfkKey`/`antiAfkInterval` at the top of `modules/gaming/crossmacro.nix`. Keep the interval under caelestia's 3-minute lock timeout.
- It runs as the `roblox-anti-afk` user service: `journalctl --user -u roblox-anti-afk` for its log.

## Input Remapper (`input-remapper.nix`)

[Input Remapper](https://github.com/sezanzeb/input-remapper) changes what each key or button of one specific device does, so a gaming keypad or a mouse's side buttons can be remapped without touching the regular keyboard. Open it from the app launcher ("Input Remapper"). It asks for your password when it opens, to read the devices.

1. Pick the device in the list and create a preset. Make one per game if they need different layouts.
2. Add a mapping, click **Record** and press the key, then type what it should send: a key (`a`, `F13`), a combination (`Control_L + c`), a mouse button (`BTN_LEFT`) or a macro (e.g. `key(1).wait(50).key(2)`). The output field autocompletes names.
3. **Apply** to start using it, and turn on **Autoload** so it's applied at every login and whenever the device is plugged in.

- One preset per device is active at a time. Switch presets in the app.
- Keys without a mapping keep doing what they did while a preset is on.
- Mapped keys still go through the keyboard layout. On US international, a key mapped to `'`, `` ` ``, `"`, `~` or `^` is a dead key, the same as typing it on the keyboard.
- Presets live in `~/.config/input-remapper-2` and are this machine's own: nothing here writes them. A config repo can keep presets and copy them into place for new installs with a module of its own; the step that makes the first `config.json` there is named `inputRemapperConfig`, so that module's step can run after it.
- If a preset stops applying, for example after a rebuild that restarted the daemon, run "input-remapper-autoload" from the launcher. Logs: `journalctl -u input-remapper` for the daemon, `journalctl --user -u input-remapper-autoload` for the login step.

## Razer lighting / Polychromatic (`openrazer.nix`)

[Polychromatic](https://polychromatic.app) sets the lighting of Razer devices, through the [OpenRazer](https://openrazer.github.io) drivers. Open it from the app launcher ("Polychromatic"), pick the device, and choose an effect, colour and brightness.

- **Log out and back in (or reboot) after the first deploy.** The OpenRazer daemon only runs for members of the `openrazer` group, which only applies to new logins. Until then Polychromatic says the daemon isn't running.
- The daemon starts at login and puts back the last lighting set, also when the device is plugged back in. Its saved settings are in `~/.config/openrazer`, not managed by Nix.
- A device that doesn't show up isn't supported by this OpenRazer version yet: [its list](https://openrazer.github.io/#devices) says which are.
- The Ripple effect lights up the keys as you press them, so the daemon has to see the presses. It can't while an Input Remapper preset is active on that device, because Input Remapper takes over its input. The other effects aren't affected.
- Log: `journalctl --user -u openrazer-daemon`.

## Graphics card settings / LACT (`lact.nix`)

[LACT](https://github.com/ilya-zlobintsev/LACT) does what AMD's Adrenalin does on Windows: the fan curve, power limit, clocks and voltage, and graphs of the card's temperature, load and power. Open it from the app launcher ("LACT"). With more than one graphics card, pick which one at the top. It's only on machines with an AMD card (`gpus` in the machine's `variables.nix`): on any other the module does nothing, switched on or not.

- **Reboot after the first deploy.** The driver's overclocking controls are unlocked as the kernel starts; until then LACT says overclocking is disabled. To check: `cat /sys/module/amdgpu/parameters/ppfeaturemask` says `0xfff7ffff`.
- What can be changed depends on the card. On graphics built into the CPU, it's mostly for the sensors.
- Undervolting: lower the voltage offset a little at a time, and play something demanding for a while after each step. Too low, and games or the whole desktop crash. LACT asks whether to keep each change, and undoes it by itself if you don't answer.
- Profiles: one can switch on by itself while a given game runs, or while GameMode is on, which it is for every game Steam starts ([above](#gamemode-steamnix)).
- The settings are in `/etc/lact/config.yaml`, not managed by Nix, and are put back at every boot. If the desktop no longer starts with them, start an older system from the boot menu, one from before LACT, or log in on a text console (Ctrl+Alt+F3); then `sudo rm /etc/lact/config.yaml` and reboot.
- With the driver unlocked the kernel counts as "tainted". It changes nothing in use, but say so when reporting a bug in the AMD driver.
- Log: `journalctl -u lactd`.

## Trainers (`trainers.nix`)

The `trainer` command runs Windows trainers (Cheat Happens, FLiNG, Cheat Engine, any standalone `.exe`) inside a Steam game's own Proton session. A trainer started any other way can't find the game, because it's in a separate Wine session.

1. In Steam, open the game's **Properties → General → Launch Options** and set them to `trainer %command%`. If you already have options there, put `trainer` first, e.g. `trainer mangohud %command%`.
2. Launch the game once. That creates its folder, `~/Games/Trainers/<game name as Steam shows it>/`.
3. Put the trainer's `.exe` in that folder (unzip it first if it came zipped). From the next launch on, the trainer starts with the game, and a notification confirms it.

- Only one `.exe` can be in the folder, or nothing starts and a notification says why. Keep extra files (READMEs, DLLs the trainer needs) next to it.
- `trainer run <exe>` starts a trainer by hand in the running game, still only for games launched with `trainer %command%`. Add the Steam app id after it if more than one is running. `trainer list` shows the running games it can reach.
- The trainer's output goes to `~/.local/state/trainer/<app id>.log`.
- Close the trainer when you quit the game. While it's open, Steam may still show the game as running.
- Only Proton games are supported; native Linux games don't run Wine for a trainer to join.
- WeMod/Wand isn't covered. It's a full app that needs .NET installed in every game's prefix, not a standalone trainer.

How it works: with `STEAM_COMPAT_LAUNCHER_SERVICE=proton` set (which `trainer %command%` does), Proton starts the game through a launcher service on the session bus, `com.steampowered.App<app id>`. The Steam Linux Runtime's `steam-runtime-launch-client --inside-app=<app id>` runs commands through that service in the game's Proton environment, with its prefix and its `wine`.

## VR headset / ALVR (`vr.nix`)

- Headset pairing — installing the ALVR client on the headset and connecting it to this PC — is done once per headset, outside Nix.
- SteamVR itself is installed and configured through Steam.

## VRChat avatars (`vrchat-avatars.nix`)

- Sign in to Unity Hub once with a Unity account (free) and let it activate the Personal licence. VRChat's SDK names the exact Unity version it needs; install that one through the Hub.
- ALCOM (or `vrc-get` in a terminal) creates the avatar project and adds VRChat's SDK to it. The VRChat sign-in is in the SDK's panel inside Unity, and uploading needs an account at the "New User" trust rank or above.
