# VMs and containers

Modules: `modules/virtualisation/`.

## Windows VM (`windows-vm.nix`)

A Windows 10 VM, for the Windows-only programs that don't run under Wine or Proton: the ones that install kernel drivers, mostly. Its screen and sound come through virt-manager ("Virtual Machine Manager" in the launcher), where it's called `windows`. No graphics card is given to it, so it isn't for games.

It's 8 GiB of RAM, 4 CPUs and a 60 GB disk, started by hand. A machine changes that in its `variables.nix`, with any of:

```nix
windowsVm = {
  memory = 12;                # GiB
  cpus = 6;
  disk = 100;                 # GB, for a disk made from now on: one that's there keeps its size
  startAtBoot = true;         # started at boot and at every deploy
  usb = [ "3142:7301" ];      # USB devices that are the VM's own
  name = "windows";           # what libvirt and the disk image call it
  network = "windows-net";    # its own NAT network
};
```

- **`usb`**: a microphone, a headset, a dongle, by the ID `lsusb` prints after "ID". Each is Windows's whenever the VM runs, and this system never uses it, even with the VM off. Other devices can be handed over for a while from virt-manager's window (Virtual Machine → Redirect USB device).
- **`name`**: changed on a machine that already has the VM, it's another VM with an empty disk. The old one's disk stays in `/var/lib/libvirt/images`, and libvirt forgets the old VM.

### One-time setup

- Put a Windows 10 ISO at `~/isos/Win10.iso` before the VM first boots, then start the VM from virt-manager: it boots from the ISO while the disk is empty. Once Windows is installed the ISO can be deleted: the VM then starts with an empty CD drive.
- After installing Windows, install the SPICE Guest Tools inside it. They make the QXL video device work (instead of a slow generic VGA driver) and provide clipboard sharing and cursor integration. Nix can't do this — it runs inside the guest.
- Install the QEMU guest agent inside Windows too: download and run [`virtio-win-guest-tools.exe`](https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/latest-virtio/virtio-win-guest-tools.exe) (the VirtIO drivers, including the serial driver the agent talks through, and the agent itself as the "QEMU Guest Agent" service). The VM already has the matching `org.qemu.guest_agent.0` channel. It lets the host check on Windows and run commands in it, e.g. `virsh -c qemu:///system qemu-agent-command windows '{"execute":"guest-ping"}'`, or `guest-exec` to run PowerShell. Those commands run as SYSTEM, which is no more than anyone in the `libvirtd` group could already do through the VM's disk and console.

### Changing the VM

Changes to the VM's definition (`windowsVm`, or `windows-vm.nix` itself) take effect on its next cold start, not on rebuild: NixVirt's default would apply them by force-stopping the running VM, so it's set not to (`restart = false`). A host reboot does it (Windows is shut down cleanly, then started with the new definition if it starts at boot), or shutting the VM down and starting it again in virt-manager. Restarting from inside Windows isn't enough: that keeps the same QEMU process, and with it the old definition.

### State

The VM disk (`/var/lib/libvirt/images/windows.qcow2`) is real data that Nix doesn't rebuild. On a host reformat, restore it from a backup kept on another drive, or let the activation script create a blank disk and reinstall Windows and what ran in it. See [installing.md](installing.md).

The images folder is marked "no copy-on-write" (`windows-vm.nix` explains why: on btrfs a VM image otherwise ends up in hundreds of thousands of pieces). A file gets that mark when it's created there, so an image restored from a backup has it; `nix shell nixpkgs#e2fsprogs -c lsattr /var/lib/libvirt/images/windows.qcow2` shows a `C` among the flags of one that does.

## Waydroid (`waydroid.nix`)

Not running anything specific right now (it was set up for Minecraft Bedrock, which doesn't work in it — [gaming.md](gaming.md#what-didnt-work)), but this applies to any Android app installed in it.

### Setup

`virtualisation.waydroid.enable` handles the kernel config, LXC and D-Bus wiring. Everything after that is interactive:

```
sudo waydroid init -s GAPPS     # system image with Play Store (add -f if a plain init was already done)
waydroid session start          # then sign into a Google account in the window that opens
```

### Window size

The window doesn't resize live, and can't: single-window mode (the default) renders Android to one fixed-resolution virtual display, so dragging the window just stretches/crops it. Waydroid's multi-window mode is meant to give each app its own resizable window, but it's broken on Hyprland — open reports on both [Hyprland's](https://github.com/hyprwm/Hyprland/issues/6400) and [Waydroid's](https://github.com/waydroid/waydroid/issues/976) trackers describe black windows or mispositioned content. What works is single-window mode with an explicit resolution:

```
waydroid prop set persist.waydroid.multi_windows false
waydroid prop set persist.waydroid.width 2560
waydroid prop set persist.waydroid.height 1440
sudo systemctl restart waydroid-container
```

To change the size, re-run the `prop set` commands with other numbers and restart the container.

### Troubleshooting

- `waydroid status` shows `Session: RUNNING` but `Container: STOPPED`: check whether Android requested a reboot from inside (`journalctl -u waydroid-container`, look for `sys.powerctl='reboot,'`). The LXC container has nothing to reboot into, so Android's `init` shutting down just kills it. `sudo systemctl restart waydroid-container` brings it back.

### State

Only `/var/lib/waydroid/data` is worth backing up — Android's `/data`: installed apps, their data, signed-in accounts. It lives on the root subvolume, so a reformat wipes it. `/var/lib/waydroid/images` and `rootfs` are the downloaded Android build (`waydroid init` recreates them), and `waydroid.cfg` (including the resolution props above) is quick to redo. For the restore order after a reinstall, see [installing.md](installing.md#in-a-terminal-fresh-install).
