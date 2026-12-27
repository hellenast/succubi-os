# A stand-in hardware-configuration.nix for the "twin" machines the install
# stick is worked out from (installer/default.nix, build-deps.py): one whose
# initrd modules differ from every machine's in hosts/, as a machine being
# installed has its own. Never built or booted.
#
# Otherwise as nixos-generate-config writes one: the import it always
# starts with (it turns the redistributable firmware on) and the CPU's
# microcode, which goes with that firmware. Both makers', since the stick
# is for either: a machine's initrd is built during its install, with its
# CPU's microcode in it, and that package has to be on the stick.
{ config, lib, modulesPath, ... }:
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot.initrd.availableKernelModules = [ "xhci_pci" "ehci_pci" "ahci" "sdhci_pci" "sd_mod" "sr_mod" ];
  boot.kernelModules = [ "kvm-intel" "kvm-amd" ];

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
