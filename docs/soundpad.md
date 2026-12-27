# Soundboard (`desktop/soundpad.nix`)

[PipeWire Soundpad](https://github.com/arabianq/pipewire-soundpad) (PWSP) plays sound files into a virtual microphone of its own, **PWSP Virtual Mic**, and on the speakers at the same time.

It's three programs:

- **`pwsp-daemon`** does the playing and owns the virtual microphone. It starts with the session and needs no attention.
- **`pwsp-gui`**, "PWSP (Soundpad)" in the launcher, is the window.
- **`pwsp-cli`** does the same from a command, which is what a key bind runs.

## First-time setup

Nothing to install or switch on. After the first deploy with this module, log out and back in once, or run `systemctl --user start pwsp-daemon`: a deploy doesn't start a new session service by itself.

1. Put sound files in `~/Music/PWSP`, the folder the window starts with. More folders are added with the **+** in its left panel: it takes a folder, not files, so go into the folder and press **Open** with nothing selected (the files in it can't be picked). MP3, WAV, FLAC, Ogg, Opus and M4A all play.
2. In the app that should hear the sounds (Discord, a game), pick **PWSP Virtual Mic** as the microphone.
3. For your voice to go through the same microphone, pick your real one in the window's settings (the gear, **Select microphone**), and tick **Always remember microphone** so it's still picked after the daemon restarts. The daemon then feeds it into the virtual microphone along with the sounds. Without this, the app hears only the sounds.

Never connect PWSP Virtual Mic back into the microphone PWSP listens to (with a loopback, say): the sound goes round in a circle and howls.

The default microphone isn't changed: apps that just use "the default" keep the one they had.

## Using it

In the window, click a folder, then a sound. The two sliders at the bottom are separate volumes: the speaker is what you hear, the microphone is what the others hear.

From a command:

```
pwsp-cli action play ~/Music/PWSP/bonk.mp3      # stops what's playing and plays this
pwsp-cli action play -c ~/Music/PWSP/bonk.mp3   # on top of what's playing
pwsp-cli action play -v 0.5 ~/Music/PWSP/bonk.mp3  # this sound at half volume
pwsp-cli action stop                            # silence
pwsp-cli set monitoring-volume 0.3              # what you hear
pwsp-cli set mic-volume 1.5                     # what the others hear; above 1 amplifies
pwsp-cli get state                              # Playing, Paused or Stopped
```

`pwsp-cli action --help`, `get --help` and `set --help` list the rest. A volume set this way lasts until the daemon restarts; `pwsp-cli action save-daemon-config` keeps it.

## On a key

In the window, the **Hotkeys** page gives a sound a key chord: one or more of Ctrl, Alt and Shift with a letter, a digit or an F key (Alt+A, Ctrl+Shift+F9). The chord works from then on, in any window and with the soundboard's own closed.

- The key still reaches the window in front: Alt+A plays the sound and the game also gets its Alt+A. Pick chords the games and apps in use don't act on.
- A chord Hyprland or the shell already uses does both things.
- The chords are Hyprland binds, made from what the page saves (`~/.config/pwsp/hotkeys.json`) at login and again each time it saves. `hyprctl binds` lists them, as `pwsp-hotkeys play <chord>`.

For keys the page can't record (the macro pad's, a key with no modifier), a Hyprland bind runs `pwsp-cli` itself. On the macro pad, that's an entry in a profile's `keys`, in the profiles a config repo's module gives the pad ([macropad.md](macropad.md#changing-what-a-control-does)):

```nix
(exec "pwsp-cli action play $HOME/Music/PWSP/bonk.mp3")
(exec "pwsp-cli action stop")
```

A press starts the sound in a few hundredths of a second, with the window open or closed.

## Notes

- **The hotkeys don't need the `input` group.** PWSP's own way is to read the keyboards itself, which takes the user in that group, and the group lets every program you run read everything typed, in any window. Here that listener is taken out of the daemon and Hyprland, which has the keyboard anyway, runs the hotkeys. Upstream's advice to join the group doesn't apply.
- **It doesn't follow caelestia's colours.** The window draws itself and only knows Light, Dark and System (its settings).
- **`soundpad://` links**: the launcher entry registers them, as upstream's does. Opening one, after the browser asks, downloads the sound file it names into `~/Music/PWSP`.
- The sounds live only on the machine they were put on. Nothing syncs `~/Music/PWSP`.
- Not in nixpkgs: it's built from source in `modules/desktop/soundpad/package.nix`, pinned to a release. A new version is a new `version`, `hash` and `cargoHash` there.
- Logs: `journalctl --user -u pwsp-daemon`.
