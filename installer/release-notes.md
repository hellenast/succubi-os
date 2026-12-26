**Pre-alpha.** SuccubiOS as an ISO: the desktop itself (Hyprland with the caelestia shell), running from a USB stick so you can look around before deciding anything, with a window that installs it. Built from @SHORT@.

It has had little use so far: it has been installed in virtual machines and on a few real computers, and started from Ventoy on others. Expect rough edges, and read the warning before you install.

## Before you install

- **Installing erases the whole disk you pick.** There is no installing next to another system. Looking around ("Try it first") touches nothing on the computer.
- A 64-bit PC (x86_64) that boots in **UEFI** mode, with **8 GB of RAM** or more to run the live desktop.
- The disk is encrypted, and its passphrase is asked at every start. There is no way to recover it.
- English (United States) is the only language so far.

## Getting the ISO

It is @SIZE@, in @PARTS@ parts, because GitHub takes no file over 2 GiB.

**Windows:** download only `Get-SuccubiOS-ISO.cmd`, put it in a folder with 12 GB free, and double-click it. It downloads the parts, joins them, checks the result and leaves `succubios-live-x86_64-linux.iso` in that folder. Windows may show "Windows protected your PC" first: "More info", then "Run anyway". It has been run on Windows and works; if it fails for you, please open an issue with what the window said.

**Linux or macOS:** download the `.part` files into one folder, then join them:

```
cat succubios-live-x86_64-linux.iso.part* > succubios-live-x86_64-linux.iso
sha256sum succubios-live-x86_64-linux.iso
```

The result has to be `@SHA256@`, the ISO's line in the `.sha256` file (the first after the comment).

## Putting it on a stick

**Ventoy works:** copy the ISO to the Ventoy stick. It starts both in Ventoy's normal mode and in GRUB2 mode (Ctrl+R in Ventoy's menu). The Ventoy partition has to be exFAT or NTFS: the file is over 4 GiB.

Any tool that writes an ISO to a USB stick works too (`dd`, Rufus in DD mode, balenaEtcher, GNOME Disks).

## Installing

The window that opens at the start (also in the launcher, as "Install SuccubiOS") asks for a name for the computer, the user, the keyboard, the disk, the modules and a password, and erases nothing before its summary's last button.

The install copies the core of the system from the stick and needs no internet: a few minutes. The other modules you left on download by themselves after the first login, once the computer is online; the update icon in the bar shows how far that has got.

The computer gets a small config of its own in `~/.succubi-os` (its name, its user, its disk, the modules it leaves out), on the system as it was at @SHORT@. After that, the bar's update icon says when there is something new, and its Deploy button installs it. [`docs/getting-started.md`](https://github.com/hellenast/succubi-os/blob/@SHA@/docs/getting-started.md) is about that folder: changing the machine through it, and adding others.

[`docs/installing.md`](https://github.com/hellenast/succubi-os/blob/@SHA@/docs/installing.md) has the rest, including `prepare-usb.sh` and `prepare-usb.ps1`, which write the stick for you and can put a config you already have on it, for installing a machine again.
