{ lib, lowMemory, isLaptop, ... }:

# Hardware support that isn't auto-detected: Bluetooth, firmware updates,
# and targeted quirks for known problematic devices (each matched by exact
# USB or DMI ID, so other machines are unaffected). GPUs are in gpu.nix;
# the auto-generated half (kernel modules, microcode) is each machine's
# hosts/<name>/hardware-configuration.nix.
let
  # ASUS desktop boards with an onboard MediaTek MT7902 Wi-Fi/Bluetooth chip
  # (USB 13d3:3596): Linux has no Wi-Fi driver for it and btusb binds its
  # Bluetooth controller but the chip never answers, flooding boot with
  # "Opcode 0x0c03 failed: -110". Deauthorizing it in both the initrd and
  # booted udev keeps btusb off it.
  blockMediatekBluetooth = ''
    ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="13d3", ATTR{idProduct}=="3596", ATTR{authorized}="0"
  '';
in
{
  # --- Bluetooth ---
  hardware.bluetooth.enable = true;
  services.blueman.enable = true; # pairing/management GUI + tray applet

  # --- Firmware updates ---
  # fwupd checks the LVFS for BIOS/UEFI, SSD and peripheral firmware.
  # Its timer only downloads the list of available firmware; nothing gets
  # installed by itself. Check and apply by hand:
  #   fwupdmgr refresh && fwupdmgr update
  services.fwupd.enable = true;

  # The daemon starts when asked something (the timer, fwupdmgr) and is
  # meant to exit after 5 idle minutes, but a daemon that took over half a
  # second to start skips that and stays loaded until the next boot: about
  # 55 MiB, which a machine with little RAM can't spare. With little
  # RAM (lowMemory) it always exits, after a minute idle, and the list
  # is downloaded once a day instead of every hour.
  services.fwupd.daemonSettings = lib.mkIf lowMemory {
    IdleTimeout = 60;
    IdleInhibitStartupThreshold = 0;
  };
  # An empty value first clears the hourly schedule of fwupd's own unit;
  # without it, the daily one would only be added next to it.
  systemd.timers.fwupd-refresh = lib.mkIf lowMemory {
    timerConfig.OnCalendar = [ "" "daily" ];
  };

  # --- Hardware quirks ---
  services.udev.extraRules = blockMediatekBluetooth + lib.optionalString isLaptop ''
    # ASUS TUF Gaming A15 FA506NFR: PCI D3cold during suspend freezes resume
    # to a permanent black screen. Keeping devices in D3hot lets it sleep and
    # wake cleanly.
    ACTION=="add|change", SUBSYSTEM=="pci", ATTR{[dmi/id]product_name}=="ASUS TUF Gaming A15 FA506NFR*", ATTR{d3cold_allowed}="0"
  '';
  boot.initrd.services.udev.rules = blockMediatekBluetooth;
}
