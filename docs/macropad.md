# Macro pad (`desktop/macropad.nix`)

A 12-key, 2-knob "mini keyboard" (USB `514c:8850`), used upright: three keys per row, four rows, knobs at the top. It has three profiles, switched on the pad itself.

The pad can only type keys, so it's set up in two halves:

- **The pad** sends a key combination nothing else uses, a different one for every key and knob on every profile. This is written to the pad once.
- **Hyprland** turns each combination into what the control does. The binds only apply to the pad, and keep working while a window holds the keyboard, as a VM's screen does.

What a control does is therefore a few lines in your config repo and a deploy ([below](#changing-what-a-control-does)). The pad itself only needs writing again if its own layout changes.

## First-time setup

After the first deploy with this module, unplug the pad and plug it back in (by cable), so the new permission applies. Then:

1. `macropad probe` should print `12 keys, 2 knobs` and what every key and knob is set to. If it warns about a different firmware, stop (Notes, below).
2. `macropad flash` writes the layout to all three profiles and reads it back. It refuses to write to a pad with another firmware, and before the first write it saves what the pad had to `~/.config/macropad-configurador/backups/before-first-flash.json`.
3. `macropad watch`, then press each key and turn each knob. It names the control it thinks sent each combination. If a name doesn't match the control you used, the pad's key numbering differs from `slotByPosition` in the module: fix the list, rebuild, flash again.

## The profiles

These are the ones a pad starts with. Keys are listed as they sit on the pad. Knob 1 is the volume on both: turn to change it, press to mute. The third profile does nothing until you give it something.

**1. Apps**

| | | |
|---|---|---|
| Zen | Helium | VSCodium |
| kitty | Thunar | Calculator |
| Vesktop | ZapZap | Spotube |
| Steam | Heroic | System monitor |

A key goes to the app's window if it has one, and starts the app if not; one for an app the machine doesn't have does nothing. Knob 2: previous/next workspace, press for the app launcher.

**2. Desktop**

| | | |
|---|---|---|
| Previous track | Play/pause | Next track |
| Screenshot (region) | Screenshot (full) | Record screen |
| Clipboard history | Emoji picker | Colour picker |
| Mute microphone | Fullscreen | Lock |

Knob 2: monitor brightness, press for the session menu.

## Changing what a control does

The profiles are a setting, `succubios.macropad.profiles`, which a module in your config repo gives a list of its own to, in place of the ones above ([getting-started.md](getting-started.md#modules-secrets-and-inputs-of-your-own) has where such a module goes). Up to three profiles, each with twelve `keys` in reading order, `knob1` and `knob2` with `left`, `press` and `right`, and optionally its `light` ([Lighting](#lighting)). What a profile leaves out does nothing.

```nix
# modules/desktop/macropad.nix in your config repo, listed in its modules/default.nix
{ config, ... }:
let
  inherit (config.succubios.macropad.actions) app launch exec shell volumeKnob;
in
{
  succubios.macropad.profiles = [
    {
      name = "mine";
      light = "green";
      keys = [
        (app "class:^(steam)$" (launch "steam"))
        (exec "pwsp-cli action play ~/Sounds/bonk.mp3")
        (shell "mediaToggle")
        null null null
        null null null
        null null null
      ];
      knob1 = volumeKnob;
    }
  ];
}
```

Named like the OS's module, as here, it's left out along with it on a machine whose `disabledModules` has `"desktop/macropad.nix"`. What `succubios.macropad.actions` holds:

- `app "class:^(vesktop)$" (launch "vesktop")`: go to a window or start the app. The first part is a Hyprland window selector (`hyprctl clients` shows an open window's `class`; it has to match in full, `(?i)` ignores case). `launch` takes the name of the app's `.desktop` file.
- `exec "command"`: run a command.
- `shell "mediaToggle"`: one of caelestia-shell's shortcuts.
- `dispatch ''hl.dsp.window.close()''`: any Hyprland dispatcher, in Lua.
- `onLockScreen (...)`: the control also works on the lock screen.
- `volumeKnob` and `micKnob`: a whole knob, for the speakers' volume and the microphone's.
- `null`: nothing.

## The pad's own settings

**Macro Pad** in the launcher (`macropad-configurator`) is an open-source configurator for this model, replacing the vendor's Windows program. Its interface is in Spanish: *Teclas* keys, *Capa* profile, *Aplicar* write to the pad, *Vaciar* clear, *Perfiles* backups, *Dispositivo* device.

- **Perfiles** lists backups. "SuccubiOS layout" is the layout described here; *Escribir* writes it to the pad, the same as `macropad flash`.
- Changing a key's combination in the app breaks its bind, since Hyprland still waits for the old one. Change what a control *does* in the profiles instead.
- **LEDs** doesn't apply to this pad: the tab sets a colour per key, which this firmware doesn't have, so it's switched off here and reports an error. Lighting is set as described below.

`macropad` is the same thing from a terminal: `probe`, `backup NAME`, `flash [FILE]`, `led N COLOUR [EFFECT]`, `restore FILE`, `watch`.

What the pad had before the first `macropad flash` is saved in `~/.config/macropad-configurador/backups/before-first-flash.json`; `macropad restore` with that file puts it back.

## Lighting

Each profile has its own lighting, and the firmware only offers a fixed palette: white, red, orange, yellow, green, cyan, blue, purple. There is no free RGB and nothing per key.

- A profile's `light` is its colour, written by `macropad flash`. Of the ones a pad starts with, profile 1 is white. A profile without `light` keeps whatever it has.
- `macropad led 1 orange` sets one profile directly. An effect can follow the colour: `on` (the default, every key lit), `off`, `press` (only the pressed key lights), `wave` and `wave-reverse` (a press sends a wave across the keys).
- The pad can't report its lighting, so this is the one setting that isn't read back after writing, and a backup doesn't include it.

## Notes

- **Only write to this pad with the tools from here.** USB id `514c:8850` is sold with at least two firmwares that store key bindings differently, and a pad accepts the wrong kind without an error and then sends nothing for every key written. `ch57x-keyboard-tool` picks the wrong kind for this id ([its issue #194](https://github.com/kriomant/ch57x-keyboard-tool/issues/194)), and so does the configurator as its author publishes it. The build here is patched to this pad's kind (`modules/desktop/macropad/k884x.py`), and `macropad flash` and `restore` first read the pad's own settings and refuse if they're stored the other way. A dead key isn't permanent: writing it again in the right format brings it back.
- The pad sends Ctrl, Shift or Ctrl+Shift (one per profile) with F13–F24 for the keys and six Japanese/Korean-keyboard keys for the knobs. No Alt or Super on purpose: the focused app still sees the modifiers, and a lone Alt opens menu bars, a lone Super the launcher, and Ctrl+Alt releases a VM's keyboard in virt-manager.
- The binds match the pad by the name Hyprland gives it, `usb-composite-device-keyboard` (`hyprctl devices`). Another device with that generic name would trigger them too.
- The configurator is a small one-person project, pinned to a commit that was read in full; what's patched is listed in `modules/desktop/macropad/package.nix`.
- Programming works over the cable only.
