{ lib, gpus, ... }:

# LACT: the graphics card's fan curve, power limit, clocks and voltage,
# with graphs of its sensors, in place of AMD's Adrenalin. In the launcher
# as "LACT". See docs/gaming.md.
#
# Only on a machine with an AMD card (its `gpus`): on any other, this
# module does nothing.
lib.mkIf (lib.elem "amd" gpus) {
  # The app, and lactd, the root daemon that changes the card's settings
  # and puts them back at every boot. They stay in /etc/lact/config.yaml,
  # which the app writes: setting services.lact.settings here would make
  # that file read-only.
  services.lact.enable = true;

  # The amdgpu driver keeps the fan curve, clocks and voltage locked until
  # its "overdrive" bit is set, as the kernel starts. It marks the kernel
  # as tainted, which only matters for reporting a bug in it.
  hardware.amdgpu.overdrive = {
    enable = true;
    # The kernel's own default (0xfff7bfff) and that bit (0x4000), nothing
    # else. nixpkgs' value also turns off GFXOFF and stutter mode, which
    # save power while the card is idle.
    ppfeaturemask = "0xfff7ffff";
  };
}
