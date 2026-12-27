# A stand-in: no real machine is like this. fresh-install.sh writes the
# file a new machine gets, from what nixos-generate-config detects on it.
# Made like one of those, with the import every one of them starts with:
# it turns the redistributable firmware on, and the CPU's microcode below
# with it.
{ config, lib, modulesPath, ... }:
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot.initrd.availableKernelModules = [ "vmd" "xhci_pci" "ahci" "nvme" "usb_storage" "sd_mod" "rtsx_usb_sdmmc" ];
  boot.kernelModules = [ "kvm-intel" ];

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
