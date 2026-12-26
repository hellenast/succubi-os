{ lib, lowMemory, ... }:

# Hardware support that isn't auto-detected: Bluetooth and firmware
# updates. GPUs are in gpu.nix; the auto-generated half (kernel modules,
# microcode) is each machine's hosts/<name>/hardware-configuration.nix.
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
}
