# Attack Shark mouse and keyboard (`desktop/attack-shark.nix`)

Settings for two devices whose own programs are for Windows: the **X3** mouse and the **X68 HE** keyboard. Both work without this module; it's for changing what's stored in them.

It hasn't been tried with the devices themselves yet: the USB ids and what the tools can do are from the tools' own pages.

## First

Unplug the device (or the mouse's receiver) and plug it back in after the first deploy, so the new permission applies. Then check that `lsusb` lists an id this module knows:

| Device | USB id |
|---|---|
| X3, on its 2.4 GHz receiver | `1d57:fa60` |
| X3, on its cable | `1d57:fa61` |
| X68 HE | `3151:502d` |

Another id is another revision or model. The tools can't open it until it has a line in `modules/desktop/attack-shark.nix`; before adding one, check that the tool knows that model.

## The mouse

**Attack Shark X3** in the launcher: DPI, polling rate, debounce, lift-off distance, buttons, macros, profiles, and the battery on the receiver. `attack-shark-x3-cli` does the same from a terminal (`attack-shark-x3-cli --help`).

- Use the receiver or the cable: it can't change settings over Bluetooth.
- On the receiver, move the mouse first if it's asleep.
- Its option to start at login does nothing here: nothing runs XDG autostart entries in this session. The settings are stored in the mouse, so it doesn't need to be running.

## The keyboard

Connect it with its cable and open one of these in Helium (Zen has no WebHID, which they need):

- [qmk.top](https://qmk.top), the vendor's own.
- [app.getsharkfin.com](https://app.getsharkfin.com), [sharkfin](https://getsharkfin.com/boards/attack-shark-x68he), open source and in beta: actuation point, rapid trigger, key remapping, lighting.

Don't update the keyboard's firmware from a page unless something is broken: the X68 HE is sold in at least three hardware revisions with the same USB id.

## Notes

- The mouse's app is a small one-person project and isn't in nixpkgs: it's built from source in `modules/desktop/attack-shark/package.nix`, pinned to a release. A new version is a new `version`, `hash` and `cargoHash` there.
