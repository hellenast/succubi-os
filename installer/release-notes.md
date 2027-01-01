@STATE@SuccubiOS as an ISO: the desktop itself (Hyprland with the caelestia shell), running from a USB stick so you can look around before deciding anything, with a window that installs it. Built from @SHORT@.

It has had little use so far: it has been installed in virtual machines and on a few real computers, and started from Ventoy on others. Expect rough edges, and read the warning before you install.

## What's new since 0.0.2

### New

- **`.rar` files can be extracted:** right-click one and choose Extract Here, or double-click it to look inside. Making one still takes WinRAR's own program.
- **Familiar names and icons in the launcher:**

  | Before | Now |
  |---|---|
  | Sober | Roblox |
  | Vesktop, and its VPN and Tor launchers | Discord |
  | ZapZap | WhatsApp |
  | Thunar File Manager | File Explorer |
  | Zen Browser (Beta) | Zen Browser |
  | Helium | Helium Browser |
  | Prism Launcher | Minecraft Launcher |
  | BedrockOnLinux | Minecraft Bedrock |
  | Mission Center | Task Manager |
  | PWSP (Soundpad) | PWSP Soundpad |

  They are the same apps, with your settings and sign-ins as they were.
- **Discord's and WhatsApp's logos in the tray.** Discord's is only the character, without the circle, and has a red dot when there are unread messages. Quit Discord and open it again after the update to see it.

### Fixed

- With the optional Proton Drive backups on, a Deploy no longer puts old wallpapers back over the ones you changed, renamed or deleted on the computer.

[Every change](https://github.com/hellenast/succubi-os/compare/v0.0.2...v0.0.3-unstable)

## Before you install

- **Installing erases the whole disk you pick.** There is no installing next to another system. Looking around ("Try it first") touches nothing on the computer.
- A 64-bit PC (x86_64) that boots in **UEFI** mode, with **8 GB of RAM** or more to run the live desktop.
- The disk is encrypted, and its passphrase is asked at every start. There is no way to recover it.
- English (United States) is the only language so far.

## The ISO

`succubios-live-x86_64-linux.iso` is @SIZE@, in @PARTS@ parts, because GitHub takes no file over 2 GiB. Its SHA-256, once joined:

```
@SHA256@
```

- [Downloading and joining it](https://github.com/hellenast/succubi-os/blob/@SHA@/docs/installing.md#only-the-iso), on Windows (`Get-SuccubiOS-ISO.cmd` does it all), Linux or macOS
- [Putting it on a stick](https://github.com/hellenast/succubi-os/blob/@SHA@/docs/installing.md#writing-the-iso-to-a-stick), Ventoy included
- [Installing](https://github.com/hellenast/succubi-os/blob/@SHA@/docs/installing.md#the-install-window), and [the computer's config afterwards](https://github.com/hellenast/succubi-os/blob/@SHA@/docs/getting-started.md)
