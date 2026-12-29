{ lib, ... }:

# What a machine's hardware scan (nixos-generate-config) may switch on that
# the core goes without: drivers and guest tools in packages of their own,
# which the install stick doesn't hold. With one of them in the core, an
# install with no network has nowhere to get it from, and sets out to build
# it from source, compiler and all.
#
# None is needed to start the machine or to get it online. The scan itself
# stays as it is in the machine's folder, so the first deploy, which builds
# the whole machine and not its core, brings them (flake.nix's coreParts).
# tests/offline-install.sh has a scan with all of them on.
{
  # Intel's AI accelerator, in Core Ultra processors.
  hardware.cpu.intel.npu.enable = lib.mkForce false;
  # Virtual machines: VirtualBox's and Hyper-V's guest tools.
  virtualisation.virtualbox.guest.enable = lib.mkForce false;
  virtualisation.hypervGuest.enable = lib.mkForce false;
}
