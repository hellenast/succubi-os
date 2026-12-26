{ pkgs, lib, inputs, username, windowsVm, ... }:

# A Windows 10 VM (KVM/QEMU via libvirt), declared with NixVirt: for the
# Windows-only programs Wine can't run, the ones with kernel-mode drivers
# among them. Its screen and sound come through SPICE, in virt-manager;
# USB devices can be given to it for good (`usb`, below). Manual steps (ISO,
# guest tools): docs/virtualisation.md.

let
  # --- The machine's own values ---
  # What `windowsVm` in a variables.nix can set (docs/machines.md), over
  # these:
  vm = {
    # What libvirt calls the VM, and its disk image. Changed on a machine
    # that already has the VM, it's another VM with an empty disk: the old
    # one's image stays in /var/lib/libvirt/images.
    name = "windows";
    # Its own NAT network.
    network = "windows-net";
    # USB devices that are the VM's, as `lsusb` writes them after "ID":
    # "1234:abcd", vendor:product. Each is Windows's whenever the VM runs,
    # and never this system's (the udev rules below).
    usb = [ ];
    # RAM in GiB, virtual CPUs, and the size in GB of a disk image made
    # here (one that's already there keeps its size).
    memory = 8;
    cpus = 4;
    disk = 60;
    # Started at boot and at every deploy. Off: started from virt-manager
    # when it's wanted.
    startAtBoot = false;
  } // windowsVm;

  # The VM's disk: the actual Windows install, real state that Nix can't
  # rebuild. After a host reformat, either restore it from a backup, or let
  # the activation script at the bottom create an empty one and reinstall
  # Windows (the ISO is already first in the boot order).
  vmDiskPath = "/var/lib/libvirt/images/${vm.name}.qcow2";

  # Windows 10 install ISO. Only needed to (re)install Windows: once it's
  # installed the ISO can go, and the VM boots with an empty CD drive.
  winIsoPath = "/home/${username}/isos/Win10.iso";

  # Each USB device's vendor and product id, apart. libvirt's XML wants
  # them as "0x1234", udev's ATTRS{idVendor} as a bare "1234".
  usbDevices = map (id: let parts = lib.splitString ":" id; in
    assert lib.assertMsg (builtins.length parts == 2)
      "windowsVm.usb: \"${id}\" isn't vendor:product, as in \"1234:abcd\"";
    { vendor = builtins.elemAt parts 0; product = builtins.elemAt parts 1; }
  ) vm.usb;

  # Each one as libvirt is told about it, one under the other as deep as the
  # VM's other devices are written below.
  usbXml = lib.concatMapStringsSep "\n    " (device: lib.concatStringsSep "\n    " [
    "<hostdev mode='subsystem' type='usb' managed='yes'>"
    "  <source>"
    "    <vendor id='0x${device.vendor}'/>"
    "    <product id='0x${device.product}'/>"
    "  </source>"
    "</hostdev>"
  ]) usbDevices;

  vmUuid = "6c4f6b8c-9f1a-4e3a-8b7d-2a1e6f9c0d21";  # stable, don't regenerate
  netUuid = "9b6a2f1e-4c3d-4a8b-9e2f-1a7c6d5b8e40"; # stable, don't regenerate

  networkXml = pkgs.writeText "${vm.network}.xml" ''
    <network>
      <name>${vm.network}</name>
      <uuid>${netUuid}</uuid>
      <forward mode='nat'/>
      <bridge name='virbr1' stp='on' delay='0'/>
      <ip address='192.168.100.1' netmask='255.255.255.0'>
        <dhcp>
          <range start='192.168.100.2' end='192.168.100.254'/>
        </dhcp>
      </ip>
    </network>
  '';

  domainXml = pkgs.writeText "${vm.name}.xml" ''
    <domain type='kvm'>
      <name>${vm.name}</name>
      <uuid>${vmUuid}</uuid>
      <memory unit='GiB'>${toString vm.memory}</memory>
      <currentMemory unit='GiB'>${toString vm.memory}</currentMemory>
      <vcpu placement='static'>${toString vm.cpus}</vcpu>
      <os firmware='efi'>
        <type arch='x86_64' machine='q35'>hvm</type>
        <boot dev='cdrom'/>
        <boot dev='hd'/>
      </os>
      <features>
        <acpi/>
        <apic/>
      </features>
      <cpu mode='host-passthrough' check='none'/>
      <clock offset='localtime'>
        <timer name='rtc' tickpolicy='catchup'/>
        <timer name='pit' tickpolicy='delay'/>
        <timer name='hpet' present='no'/>
      </clock>
      <on_poweroff>destroy</on_poweroff>
      <on_reboot>restart</on_reboot>
      <on_crash>destroy</on_crash>
      <devices>
        <emulator>${pkgs.qemu_kvm}/bin/qemu-system-x86_64</emulator>

        <disk type='file' device='disk'>
          <driver name='qemu' type='qcow2'/>
          <source file='${vmDiskPath}'/>
          <target dev='sda' bus='sata'/>
        </disk>

        <!-- startupPolicy='optional': if the ISO is missing, the VM starts
             with an empty drive instead of refusing to start at all. The
             ISO only matters for (re)installing Windows. -->
        <disk type='file' device='cdrom'>
          <driver name='qemu' type='raw'/>
          <source file='${winIsoPath}' startupPolicy='optional'/>
          <target dev='sdb' bus='sata'/>
          <readonly/>
        </disk>

        <interface type='network'>
          <source network='${vm.network}'/>
          <model type='e1000e'/>
        </interface>

        <input type='tablet' bus='usb'/>
        <input type='keyboard' bus='usb'/>
        <!-- piix3-uhci (USB 1.1), not qemu-xhci: Windows guests routinely
             fail to enumerate full/low-speed USB-audio devices (a USB
             microphone, 12 Mb/s) through an emulated xHCI root hub — QEMU
             shows the device attached, but Windows never sees a connect
             event and Device Manager shows nothing. UHCI matches such a
             device's native speed and reliably fixes this. -->
        <controller type='usb' model='piix3-uhci'/>

        <graphics type='spice' autoport='yes'/>
        <video>
          <model type='qxl' vram='65536'/>
        </video>
        <sound model='ich9'/>
        <channel type='spicevmc'>
          <target type='virtio' name='com.redhat.spice.0'/>
        </channel>
        <!-- QEMU guest agent: lets the host query Windows and run commands
             in it (virsh qemu-agent-command, guest-exec), for fixing things
             from the host without opening the VM. Needs the agent
             installed in Windows (virtio-win-guest-tools.exe, see
             docs/virtualisation.md). libvirt picks the socket path. -->
        <channel type='unix'>
          <target type='virtio' name='org.qemu.guest_agent.0'/>
        </channel>

        <!-- The USB devices of the VM's own (`usb`), passed straight into
             it by their USB IDs, so Windows uses them directly. While the
             VM is running they are NOT visible on the Linux host —
             expected, they're exclusively claimed by the guest. -->
        ${usbXml}
      </devices>
    </domain>
  '';
in
{
  imports = [ inputs.nixvirt.nixosModules.default ];

  # Manage VMs without sudo (applies after logging out and back in).
  users.users.${username}.extraGroups = [ "libvirtd" ];

  # KVM/QEMU + libvirt. SPICE carries display and audio, which is plenty for
  # desktop programs — no GPU passthrough (VFIO), so not for games.
  # virt-manager is the GUI for the VM's screen and for poking at it by hand.
  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      package = pkgs.qemu_kvm;
      runAsRoot = true;
    };
    # The default, "suspend", saves the running VM's memory on host
    # shutdown and restores it on the next boot. That snapshot records a
    # passed-through USB device's bus/device address, which can change
    # across a reboot, so the restore intermittently fails ("Unable to find
    # device <bus>.<device> in list of active USB devices") and the device stays
    # broken. A clean guest shutdown means every boot is a cold start
    # instead.
    onShutdown = "shutdown";
    # NixVirt starts the VM at boot where it's set to (`startAtBoot`),
    # after it has started the VM's network. With the default, "start",
    # libvirt-guests also restarts whatever was running at shutdown, but it
    # runs before NixVirt brings the network up, so it fails ("network
    # '${vm.network}' is not active") and the unit shows as failed on every
    # boot that follows a shutdown with the VM running.
    onBoot = "ignore";
  };
  programs.virt-manager.enable = true;

  # At boot, the udev rules below (unbinding the host's drivers from the
  # VM's USB devices) and libvirtd starting the VM happen at about the same
  # time. If QEMU claims a device before the unbind finishes, the claim
  # silently half-fails: QEMU reports it attached, but never owns its
  # interfaces, and it doesn't appear in Windows until it's
  # detached/reattached. Waiting for udev to settle before libvirtd starts
  # guarantees the unbind is done.
  systemd.services.libvirtd.preStart = ''
    ${pkgs.systemd}/bin/udevadm settle --timeout=30
  '';

  # Lets virt-manager/SPICE clients hand other USB devices to the VM on the
  # fly (the ones in `usb` are passed through permanently, above).
  virtualisation.spiceUSBRedirection.enable = true;

  # A device in `usb` belongs to the VM, so the host's snd-usb-audio/usbhid
  # drivers (a microphone's, a headset's) are unbound from it whenever they
  # bind. QEMU takes the device from the host on VM start anyway, but if it
  # re-enumerates while the VM is running (hub power blip, device reset),
  # the kernel rebinds the host drivers and nothing makes QEMU take it
  # back — it silently vanishes from Windows until a full VM restart. With
  # these rules the host never holds on to it.
  services.udev.extraRules = lib.concatMapStrings (device: ''
    ACTION=="bind", SUBSYSTEM=="usb", DRIVER=="snd-usb-audio", ATTRS{idVendor}=="${device.vendor}", ATTRS{idProduct}=="${device.product}", RUN+="${pkgs.bash}/bin/sh -c 'echo -n $kernel > /sys/bus/usb/drivers/snd-usb-audio/unbind'"
    ACTION=="bind", SUBSYSTEM=="usb", DRIVER=="usbhid", ATTRS{idVendor}=="${device.vendor}", ATTRS{idProduct}=="${device.product}", RUN+="${pkgs.bash}/bin/sh -c 'echo -n $kernel > /sys/bus/usb/drivers/usbhid/unbind'"
  '') usbDevices;

  # No polkit password prompt for routine libvirt actions (start/stop/create
  # VM) for members of the "libvirtd" group (added at the top).
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.libvirt.unix.manage" &&
          subject.isInGroup("libvirtd")) {
        return polkit.Result.YES;
      }
    });
  '';

  # NixVirt defines the network and VM above in libvirt on every rebuild,
  # idempotently, so nothing has to be set up in virt-manager by hand.
  virtualisation.libvirt.enable = true;

  virtualisation.libvirt.connections."qemu:///system" = {
    networks = [
      {
        definition = networkXml;
        active = true;
      }
    ];
    domains = [
      {
        definition = domainXml;
        # true: NixVirt starts it (at boot and on rebuild) if it isn't
        # running. null: left as it is, running or not.
        active = if vm.startAtBoot then true else null;
        # By default NixVirt applies a changed definition right away by
        # destroying the running VM (a hard power-off, no Windows shutdown)
        # and starting it again. Off: a rebuild only updates the saved
        # definition, and Windows picks it up on its next cold start — the
        # next host reboot (a clean guest shutdown, onShutdown above, then
        # NixVirt starts it) or a shutdown and start in virt-manager.
        restart = false;
      }
    ];
  };

  # Creates an empty disk image if there isn't one yet (first install, or a
  # reformat without a restored backup). Does nothing once the file exists.
  #
  # The images folder is marked "no copy-on-write" first (chattr +C). btrfs
  # normally never overwrites a block in place: a changed block is written
  # somewhere else. For ordinary files that's what makes it safe, but a VM
  # image is one huge file that Windows rewrites a few blocks of all day,
  # and it ends up scattered over the disk in hundreds of thousands of
  # pieces, which makes the VM slower and slower. Without copy-on-write the
  # image is written in place, like on any other filesystem. The price:
  # btrfs keeps no checksums for such a file (so the monthly scrub,
  # system/disk-health.nix, can't check it) and doesn't compress it.
  #
  # A file only gets the mark when it's created, from its folder. An image
  # made before this was here has to be copied once to pick it up:
  # docs/virtualisation.md has the steps.
  system.activationScripts.windowsVmDisk = lib.stringAfter [ "var" ] ''
    mkdir -p "$(dirname ${vmDiskPath})"
    ${pkgs.e2fsprogs}/bin/chattr +C "$(dirname ${vmDiskPath})" 2> /dev/null || true
    if [ ! -f "${vmDiskPath}" ]; then
      ${pkgs.qemu_kvm}/bin/qemu-img create -f qcow2 "${vmDiskPath}" ${toString vm.disk}G
    fi
  '';
}
