{ pkgs, host }:

# An app that goes fullscreen on a screen that can do HDR leaves the screen
# as it was (cm_auto_hdr, home/hyprland.nix): VSCodium, as every app built
# on Chromium, takes the HDR Hyprland offers, and Hyprland then warned that
# the screen isn't in 10-bit mode.
#
#   nix build .#checks.x86_64-linux.fullscreen-hdr -L
#
# In a VM with the real Hyprland and VSCodium. The VM's screen can't do HDR,
# so Hyprland is told it can. Without a graphics card VSCodium doesn't take
# the offer, so what's looked at is whether it gets one, in what Hyprland
# tells it. Then the same with Hyprland's own default: it has to get one
# there, or nothing was tested.
#
# `host` is the core of the example desktop (flake.nix's machineParts).
# What a VM can't have is swapped out as in tests/desktop-boot.nix, which
# says why.
pkgs.testers.runNixOSTest {
  name = "fullscreen-hdr";

  node.specialArgs = host.specialArgs;
  node.pkgsReadOnly = false;

  nodes.machine = { lib, ... }: {
    imports = host.modules;

    virtualisation.memorySize = 4096;
    virtualisation.cores = 4;
    virtualisation.diskSize = 4096;
    virtualisation.qemu.options = [ "-vga none" "-device virtio-gpu-pci,xres=1920,yres=1080" ];
    virtualisation.restrictNetwork = true;
    disko.enableConfig = false;
    boot.plymouth.enable = lib.mkForce false;
  };

  testScript = let
    user = host.specialArgs.username;
  in ''
    import json

    def as_user(command: str) -> str:
        return (f"su ${user} -s /bin/sh -c 'export XDG_RUNTIME_DIR=/run/user/$(id -u ${user}); "
                f"export HYPRLAND_INSTANCE_SIGNATURE=$(ls $XDG_RUNTIME_DIR/hypr | head -n 1); "
                f"export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus; "
                f"export WAYLAND_DISPLAY=$(basename $(ls $XDG_RUNTIME_DIR/wayland-* | grep -v lock | head -n 1)); {command}'")

    def hyprctl(command: str) -> str:
        return machine.succeed(as_user(f"hyprctl {command}"))

    def lua(code: str) -> None:
        said = hyprctl(f'eval "{code}"').strip()
        assert said == "ok", f"{code}: {said}"

    def editor() -> dict:
        found = [w for w in json.loads(hyprctl("clients -j")) if "codium" in w["class"].lower()]
        return found[0] if found else {}

    # How often Hyprland told it HDR is what suits the window best: 11 is
    # HDR's transfer function (st2084_pq) in Wayland's color-management-v1.
    def offered() -> int:
        return int(machine.succeed("grep -a -c 'info_v1.*tf_named(11)' /tmp/codium.log || true").strip())

    def fullscreen(on: bool) -> None:
        lua(f"hl.dispatch(hl.dsp.window.fullscreen({{ mode = [[fullscreen]], action = [[{'set' if on else 'unset'}]], window = [[address:{editor()['address']}]] }}))")
        retry(lambda _: (editor()["fullscreen"] == 2) == on, timeout_seconds=20)

    machine.wait_until_succeeds(as_user("hyprctl version"), timeout=180)
    machine.wait_until_succeeds(as_user("hyprctl layers") + " | grep -q caelestia", timeout=180)
    lua("hl.monitor({ output = [[]], mode = [[preferred]], position = [[auto]], scale = 1, supports_wide_color = 1, supports_hdr = 1 })")

    machine.succeed(as_user("WAYLAND_DEBUG=1 setsid ${pkgs.vscodium}/bin/codium --verbose --ozone-platform=wayland >/tmp/codium.log 2>&1 &"))
    retry(lambda _: editor() != {}, timeout_seconds=120)
    assert not editor()["xwayland"], "VSCodium runs in X11, which has no HDR to take"
    machine.sleep(10)

    with subtest("fullscreen, an app isn't offered HDR"):
        machine.succeed("grep -a -q 'info_v1.*tf_named' /tmp/codium.log")
        fullscreen(True)
        machine.sleep(6)
        assert offered() == 0, "it was offered HDR"
        fullscreen(False)

    with subtest("with Hyprland's own default it would have been"):
        lua("hl.config({ render = { cm_auto_hdr = 1 } })")
        fullscreen(True)
        retry(lambda _: offered() > 0, timeout_seconds=30)
  '';
}
