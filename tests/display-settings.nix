{ pkgs, host }:

# The screens' settings (home/display), in a VM with the real Hyprland, two
# screens and the shell: tried, gone back from by Hyprland's own timer with
# nobody there to click, kept, and still so after Hyprland reads its config
# again and after a new login. And the settings window's Display page, with
# the mouse.
#
#   nix build .#checks.x86_64-linux.display-settings -L
#
# `host` is the core of the example desktop (flake.nix's machineParts).
# What a VM can't have is swapped out as in tests/desktop-boot.nix, which
# says why.
pkgs.testers.runNixOSTest {
  name = "display-settings";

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
    from typing import Any

    def as_user(command: str) -> str:
        return (f"su ${user} -s /bin/sh -c 'export XDG_RUNTIME_DIR=/run/user/$(id -u ${user}); "
                f"export PATH=/etc/profiles/per-user/${user}/bin:$PATH; "
                f"export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t $XDG_RUNTIME_DIR/hypr | head -n 1); "
                f"export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus; "
                f"export WAYLAND_DISPLAY=$(basename $(ls $XDG_RUNTIME_DIR/wayland-* | grep -v lock | head -n 1)); {command}'")

    def hyprctl(command: str) -> str:
        return machine.succeed(as_user(f"hyprctl {command}"))

    def screens() -> dict:
        return {m["name"]: (m["width"], m["height"], m["x"], m["y"], round(m["scale"], 2), m["transform"]) for m in json.loads(hyprctl("monitors all -j"))}

    def wait_for(what: str, true, seconds: int = 20) -> None:
        with machine.nested(f"waiting for {what}"):
            try:
                retry(lambda _: true(), timeout_seconds=seconds)
            except Exception:
                machine.screenshot("failed")
                print(screens())
                print(hyprctl("configerrors"))
                raise AssertionError(f"never: {what}")

    def display(command: str) -> str:
        return machine.succeed(as_user(f"succubi-display {command}"))

    def ready() -> None:
        machine.wait_until_succeeds(as_user("hyprctl layers | grep -q caelestia"), timeout=120)
        errors = hyprctl("configerrors").strip()
        assert errors == "", f"Hyprland's config has errors: {errors}"

    def click(x: float, y: float) -> None:
        hyprctl(f"eval \"hl.dispatch(hl.dsp.cursor.move({{ x = {int(x)}, y = {int(y)} }}))\"")
        machine.succeed("sleep 0.5")
        machine.send_monitor_command("mouse_button 1")
        machine.succeed("sleep 0.1")
        machine.send_monitor_command("mouse_button 0")
        machine.succeed("sleep 0.5")

    # The VM's own mouse, which says where it is and not how far it went:
    # in 32768ths of all the screens together.
    def point(x: float, y: float) -> None:
        everything = screens().values()
        across, down = max(m[2] + m[0] for m in everything), max(m[3] + m[1] for m in everything)
        event: Any = {"events": [
            {"type": "abs", "data": {"axis": "x", "value": int(x / across * 32767)}},
            {"type": "abs", "data": {"axis": "y", "value": int(y / down * 32767)}},
        ]}
        assert machine.qmp_client is not None
        machine.qmp_client.send("input-send-event", event)
        machine.succeed("sleep 0.1")
        print("pointer", (x, y), hyprctl("cursorpos").strip())

    machine.start()
    machine.wait_until_succeeds("pgrep -u ${user} -x '\\.?Hyprland(-wrapp)?'", timeout=180)
    ready()

    first = screens()
    assert len(first) == 1, f"screens: {first}"
    name = next(iter(first))
    own = first[name]
    print(json.loads(hyprctl("monitors all -j"))[0]["availableModes"])
    # A second one, which nothing is drawn on but Hyprland treats as any.
    hyprctl("output create headless SECOND")
    wait_for("the second screen", lambda: "SECOND" in screens())
    machine.sleep(5)

    wanted = f"\"{name} 1280x720@60.00 0x0 1 0\" \"SECOND 1920x1080@60.00 1280x0 1.5 1\""
    small = {name: (1280, 720, 0, 0, 1.0, 0), "SECOND": (1920, 1080, 1280, 0, 1.5, 1)}

    with subtest("tried, and back by itself with nobody to say anything"):
        before = screens()
        display(f"try {wanted}")
        wait_for("both to be as tried", lambda: screens() == small, 8)
        assert display("get") == "", "it's saved before anyone said so"
        # Nothing of the shell's is needed for the way back.
        machine.succeed("systemctl --user -M ${user}@ stop caelestia.service || true")
        wait_for("Hyprland to go back", lambda: screens() == before, 25)
        assert "too late" in machine.fail(as_user("succubi-display keep 2>&1"))
        machine.succeed("systemctl --user -M ${user}@ start caelestia.service || true")

    with subtest("kept, it stays past the time to say so, and past a reload"):
        display(f"try {wanted}")
        wait_for("both to be as tried", lambda: screens() == small, 8)
        display("keep")
        machine.sleep(18)
        assert screens() == small, f"it didn't stay: {screens()}"
        hyprctl("reload")
        machine.sleep(2)
        assert screens() == small, f"it didn't stay after a reload: {screens()}"

    with subtest("Hyprland takes the scales the page offers as they are"):
        display(f"try \"{name} 1920x1080@60.00 -1152x0 1.666667 0\"")
        wait_for("the scale", lambda: screens()[name] == (1920, 1080, -1152, 0, 1.67, 0), 8)
        display("revert")
        wait_for("the ones that were kept", lambda: screens() == small, 8)

    with subtest("a mode the screen doesn't have isn't the end of it"):
        display(f"try \"{name} 1234x567@89.00 0x0 1 0\"")
        machine.sleep(2)
        display("revert")
        wait_for("the ones that were kept", lambda: screens() == small, 8)

    with subtest("still so at the next login"):
        old = machine.succeed("pgrep -u ${user} -x '\\.?Hyprland(-wrapp)?'").strip()
        machine.succeed("systemctl restart greetd.service")
        machine.wait_until_succeeds(f"pgrep -u ${user} -x '\\.?Hyprland(-wrapp)?' | grep -vx '{old}'", timeout=60)
        machine.sleep(5)
        ready()
        assert screens()[name] == small[name], f"at the next login: {screens()}"

    with subtest("and forgotten, the machine's own"):
        display("reset")
        wait_for("the first ones", lambda: screens()[name] == own, 8)

    with subtest("the settings window's page"):
        hyprctl("output create headless SECOND")
        wait_for("the second screen", lambda: "SECOND" in screens())
        machine.sleep(5)
        machine.succeed(as_user("caelestia shell ipc nexus open"))
        wait_for("the settings window", lambda: any("ettings" in w["title"] or "exus" in w["title"] or "quickshell" in w["class"] for w in json.loads(hyprctl("clients -j"))))
        machine.sleep(4)
        window = next(w for w in json.loads(hyprctl("clients -j")) if w["class"] == "org.quickshell")
        left, top = window["at"]
        # Display, in the list of pages.
        click(left + 240, top + 472)
        machine.sleep(3)
        machine.screenshot("page")
        # The second screen, dragged from the right of the first to its left,
        # all of it by the VM's own mouse.
        x, y = left + 1010, top + 183
        hyprctl(f"eval \"hl.dispatch(hl.dsp.cursor.move({{ x = {x}, y = {y} }}))\"")
        machine.succeed("sleep 0.5")
        machine.send_monitor_command("mouse_button 1")
        for step in range(1, 11):
            point(x - 42 * step, y)
        machine.succeed("sleep 0.5")
        machine.screenshot("dragging")
        machine.send_monitor_command("mouse_button 0")
        machine.sleep(2)
        machine.screenshot("dragged")
        assert display("get") == "", "a drag alone saved something"
        # Apply, at the right under the rows.
        click(left + 1257, top + 648)
        wait_for("the second screen to be the left one", lambda: screens()[name][2:4] == (1920, 0) and screens()["SECOND"][2:4] == (0, 0), 8)
        machine.sleep(2)
        machine.screenshot("question")
        # Keep is where Apply was, on a screen that's now further right.
        click(1920 + left + 1257, top + 648)
        wait_for("it to be saved", lambda: "SECOND 1920x1080@60.00 0x0 1 0" in display("get"), 8)
        machine.sleep(2)
        click(1920 + left + 1257, top + 370)
        machine.sleep(2)
        machine.screenshot("kept")
  '';
}
