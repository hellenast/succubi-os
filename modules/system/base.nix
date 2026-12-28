{ lib, pkgs, username, userDescription, hostname, timeZone, defaultLocale, consoleKeyMap, lowMemory, ... }:

# The basics every install of this config needs: machine identity, locale,
# the user account and a few CLI tools. All the values come from
# variables.nix and the machine's hosts/<name>/variables.nix.
{
  # --- Networking ---
  networking.hostName = hostname;
  networking.networkmanager.enable = true;

  # mDNS (Avahi): every machine answers to <its hostname>.local on the
  # network it's on, and can look those names up (IPv4 only: nss-mdns4).
  # Their addresses come from DHCP and nothing else on the network knows
  # their names: this is how machines on the same network find each
  # other (for SSH, system/ssh.nix, or a server one of them runs).
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
    settings.publish = {
      disable-publishing = false;
      publish-addresses = true;
    };
  };

  # --- Firmware ---
  # linux-firmware without what no x86 PC has: Snapdragon chips (but for
  # the modems among them, which come on cards), Mellanox's and Marvell's
  # network switches, and NXP's ARM boards. Nearly half of the package,
  # which is already compressed file by file: 380 MiB on every machine's
  # disk, and on the install stick, where it was the largest thing.
  nixpkgs.overlays = [ (_: prev: {
    linux-firmware = prev.runCommand "linux-firmware-${prev.linux-firmware.version}" {
      inherit (prev.linux-firmware) version meta;
    } ''
      mkdir -p $out
      cp -r --no-preserve=mode ${prev.linux-firmware}/lib $out/
      cd $out/lib/firmware
      find qcom -mindepth 1 -maxdepth 1 ! -name 'sdx*' -exec rm -r {} +
      rm -r mellanox mrvl/prestera dpaa2
      # Links to what's gone.
      find . -xtype l -delete
      # What a PC's Wi-Fi, graphics and processor take is still there.
      for kept in amdgpu i915 nvidia intel ath11k mediatek rtw89 brcm amd-ucode; do
        [ -n "$(ls -A "$kept")" ] || { echo "linux-firmware has no $kept"; exit 1; }
      done
    '';
  }) ];

  # dbus-broker instead of the reference D-Bus daemon: the same protocol,
  # faster and lighter, and what Fedora and Arch ship. Takes over at the
  # next boot; the running bus isn't swapped under the session.
  services.dbus.implementation = "broker";

  # --- Logs ---
  # The journal stops at 500 MiB on /var/log instead of journald's default,
  # up to 4 GiB: weeks of logs still fit, and old ones go first.
  services.journald.settings.Journal.SystemMaxUse = "500M";

  # --- /tmp ---
  # /tmp in RAM (a tmpfs, at most half of it) instead of on the encrypted
  # SSD: what programs drop there is fast, never written to the disk, and
  # gone at every boot. Not with lowMemory: anything kept there would take
  # RAM the machine can't spare. Nix builds go to /nix/var/nix/builds instead
  # (nix.nix), so a big one can't fill it.
  boot.tmp.useTmpfs = !lowMemory;

  # --- Docs ---
  # No NixOS options manual (`man configuration.nix`, `nixos-help`): it's
  # generated from every option of every module on each deploy, a good part
  # of the time before the build itself starts. search.nixos.org has the
  # same, for the current release. Package man pages stay.
  documentation.nixos.enable = false;
  # Nor the packages' HTML and info manuals (PipeWire's alone are 50 MiB),
  # which nothing here opens, and which the install stick would carry.
  documentation.doc.enable = false;
  documentation.info.enable = false;

  # --- Time / locale ---
  time.timeZone = timeZone;
  i18n.defaultLocale = defaultLocale;

  # TTY keymap, matching the layout Hyprland uses (home/hyprland.nix). Only
  # affects plain virtual consoles.
  console.keyMap = consoleKeyMap;

  # The LUKS passphrase is typed in the initrd, before that keymap normally
  # loads, so the kernel's built-in US layout reads it. With a non-US
  # keyboard (ABNT2, say), the keymap is loaded there too, so the
  # passphrase is typed the way the keys say; fresh-install.sh switches the
  # live ISO to the same keymap before disko asks for it. US-based keymaps
  # (us-acentos, for one) are left out: the built-in US map types the
  # same characters, without dead keys getting in the way of a passphrase.
  console.earlySetup = !(consoleKeyMap == "us" || lib.hasPrefix "us-" consoleKeyMap);

  # --- User ---
  # More groups are added by the modules that need them (docker in
  # apps/dev.nix, libvirtd in virtualisation/windows-vm.nix). Group changes
  # only apply after logging out and back in.
  users.users.${username} = {
    isNormalUser = true;
    description = userDescription;
    extraGroups = [ "networkmanager" "wheel" "video" "audio" ];
    shell = pkgs.fish;
  };
  # Needed system-wide for fish to work as a login shell (vendor
  # completions, /etc/shells entry). The user's fish config is in
  # home/terminal.nix.
  programs.fish.enable = true;

  environment.systemPackages = with pkgs; [
    git       # version control
    wget      # command-line downloader
    curl      # command-line HTTP client
    usbutils  # lsusb, for finding USB vendor/product ids (virtualisation/windows-vm.nix)
    jq        # reads and filters JSON (API answers, config files, `nix ... --json`)
    file      # says what kind of file something is
  ];

  # The NixOS release this machine was first installed with. Don't bump it
  # on upgrades — it only controls stateful defaults (database formats,
  # etc.), not which package versions are installed.
  system.stateVersion = "26.11";
}
