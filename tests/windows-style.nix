{ pkgs, host }:

# Windows that lie over each other (home/windows), in a VM with the real
# Hyprland, its title bars' plugin and the shell: switched on with windows
# open, what the title bar's buttons and the keys do, by the mouse and the
# keyboard, and switched off again.
#
#   nix build .#checks.x86_64-linux.windows-style -L
#
# `host` is the core of the example desktop (flake.nix's machineParts).
# What a VM can't have is swapped out as in tests/desktop-boot.nix, which
# says why.
let
  # An X11 app that draws its own title bar, as Steam does: pressed, it asks
  # for the window to be moved, and leaves the rest to who manages them.
  ownBar = pkgs.writers.writePython3Bin "x11-own-bar" { libraries = [ pkgs.python3Packages.xlib ]; flakeIgnore = [ "E501" ]; } ''
    from Xlib import X, display
    from Xlib.protocol import event

    d = display.Display()
    root = d.screen().root
    w = root.create_window(0, 0, 700, 450, 0, d.screen().root_depth, background_pixel=0x204060, event_mask=X.ButtonPressMask)
    w.set_wm_class("steam", "steam")
    w.set_wm_name("own")
    w.map()
    while True:
        e = d.next_event()
        if e.type == X.ButtonPress:
            d.ungrab_pointer(e.time)
            root.send_event(
                event.ClientMessage(window=w, client_type=d.intern_atom("_NET_WM_MOVERESIZE"), data=(32, [e.root_x, e.root_y, 8, 1, 1])),
                event_mask=X.SubstructureRedirectMask | X.SubstructureNotifyMask,
            )
            d.flush()
  '';
  otherBuild = pkgs.runCommand "hyprbars-other-build" { } ''
    mkdir -p $out/lib
    cp ${(import ../modules/home/windows { inherit pkgs; }).titleBars}/lib/libhyprbars.so $out/lib/
  '';
in
pkgs.testers.runNixOSTest {
  name = "windows-style";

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

    # Freed memory is written over: something that still reads it, as a
    # plugin's leftovers can, falls over here every time and not only now
    # and then.
    environment.sessionVariables.MALLOC_PERTURB_ = "165";
  };

  testScript = let
    user = host.specialArgs.username;
  in ''
    import json
    from typing import Any

    def as_user(command: str) -> str:
        return (f"su ${user} -s /bin/sh -c 'export XDG_RUNTIME_DIR=/run/user/$(id -u ${user}); "
                f"export PATH=/etc/profiles/per-user/${user}/bin:$PATH; "
                f"export HYPRLAND_INSTANCE_SIGNATURE=$(ls $XDG_RUNTIME_DIR/hypr | head -n 1); "
                f"export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus; "
                f"export WAYLAND_DISPLAY=$(basename $(ls $XDG_RUNTIME_DIR/wayland-* | grep -v lock | head -n 1)); {command}'")

    def hyprctl(command: str) -> str:
        return machine.succeed(as_user(f"hyprctl {command}"))

    def windows() -> dict:
        # By title: each terminal here has one of its own.
        return {w["title"]: w for w in json.loads(hyprctl("clients -j"))}

    def active() -> str:
        return json.loads(hyprctl("activewindow -j")).get("title", "none")

    def wait_for(what: str, true) -> None:
        with machine.nested(f"waiting for {what}"):
            try:
                retry(lambda _: true(), timeout_seconds=20)
            except Exception:
                machine.screenshot("failed")
                print(json.dumps(windows(), indent=1))
                print(hyprctl("configerrors"))
                raise AssertionError(f"never: {what}")

    def no_errors() -> None:
        errors = hyprctl("configerrors").strip()
        assert errors == "", f"Hyprland's config has errors: {errors}"

    def terminal(name: str, of: str = "kitty") -> None:
        machine.succeed(as_user(f"setsid kitty -o confirm_os_window_close=0 --class {of} --title {name} sleep 1000 >/dev/null 2>&1 &"))
        wait_for(f"{name} to open", lambda: name in windows())

    def layout(wanted: str) -> None:
        machine.succeed(as_user(f"succubi-windows set {wanted}"))
        no_errors()

    def box(name: str) -> tuple:
        w = windows()[name]
        return (*w["at"], *w["size"])

    def click(x: float, y: float) -> None:
        # hyprctl puts the pointer there; the click is the VM's mouse's.
        hyprctl(f"eval \"hl.dispatch(hl.dsp.cursor.move({{ x = {int(x)}, y = {int(y)} }}))\"")
        machine.sleep(1)
        machine.send_monitor_command("mouse_button 1")
        machine.succeed("sleep 0.1")
        machine.send_monitor_command("mouse_button 0")

    # A drag by the mouse: held down at one place, and moved to each of the
    # others. It ends with drop().
    def move(x: float, y: float) -> None:
        for off in (6, 3, 0):
            hyprctl(f"eval \"hl.dispatch(hl.dsp.cursor.move({{ x = {int(x) + off}, y = {int(y) + off} }}))\"")
            machine.succeed("sleep 0.05")

    def drag(start: tuple, *places: tuple) -> None:
        move(*start)
        machine.send_monitor_command("mouse_button 1")
        machine.succeed("sleep 0.2")
        # The drag starts where the button went down.
        for place in (start, *places):
            move(*place)
        machine.succeed("sleep 0.3")

    def drop() -> None:
        machine.send_monitor_command("mouse_button 0")
        machine.succeed("sleep 0.3")

    def bar(name: str) -> tuple:
        x, y, width, _ = box(name)
        return (x + width / 3, y - 16)

    def tile_dragged() -> None:
        x, y, width, height = box("two")
        key("meta_l", True)
        drag((x + width / 2, y + height / 2), middle, (left + 5, 500))
        assert not previewed(), "a tile being dragged shows where it would snap to"
        drop()
        key("meta_l", False)

    def previewed() -> bool:
        return "caelestia-snap-preview" in hyprctl("layers")

    # The VM's keyboard, a key at a time.
    def key(name: str, down: bool) -> None:
        event: Any = {"events": [{"type": "key", "data": {"down": down, "key": {"type": "qcode", "data": name}}}]}
        assert machine.qmp_client is not None
        machine.qmp_client.send("input-send-event", event)
        machine.succeed("sleep 0.1")

    def tap(name: str) -> None:
        key(name, True)
        key(name, False)

    def press(modifier: str, name: str) -> None:
        key(modifier, True)
        tap(name)
        key(modifier, False)

    # The title bar's buttons, from the right: 12 of padding, then each
    # with 8 before it and 20 wide, in a bar 32 high on top of the window.
    def button(name: str, number: int) -> None:
        x, y, width, _ = box(name)
        click(x + width - 12 - 8 - 10 - number * 28, y - 16)

    machine.start()
    machine.wait_until_succeeds("pgrep -u ${user} -x '\\.?Hyprland(-wrapp)?'", timeout=180)
    machine.wait_until_succeeds(as_user("hyprctl layers | grep -q caelestia"), timeout=240)
    machine.sleep(10)

    compositor = "pgrep -u ${user} -x '\\.?Hyprland(-wrapp)?'"
    started_as = machine.succeed(compositor)

    with subtest("tiles, and no plugin, on a new install"):
        assert machine.succeed(as_user("succubi-windows get")).strip() == "tiles"
        assert "hyprbars" not in hyprctl("plugin list")
        no_errors()
        terminal("one")
        terminal("two")
        assert not windows()["one"]["floating"] and not windows()["two"]["floating"]

    with subtest("switched on, the windows that are open float, with a title bar"):
        layout("floating")
        assert "hyprbars" in hyprctl("plugin list")
        wait_for("both to float", lambda: all(windows()[name]["floating"] for name in ("one", "two")))
        terminal("three")
        wait_for("a new one to float", lambda: windows()["three"]["floating"])
        machine.sleep(2)
        machine.screenshot("floating")
        area = json.loads(hyprctl("monitors -j"))[0]
        left, top, right, bottom = area["reserved"]

    with subtest("each has a place of its own, inside the screen"):
        assert len({box(name)[:2] for name in windows()}) == 3, "two windows start in the same place"

    with subtest("maximise fills the screen but for the bar, and again puts it back"):
        before = box("three")
        button("three", 1)
        wait_for("three to be maximised", lambda: box("three")[2] > area["width"] * 0.9)
        x, y, width, height = box("three")
        assert x >= left and y - 32 >= top and x + width <= area["width"] - right and y + height <= area["height"] - bottom, f"maximised to {box('three')}"
        machine.sleep(1)
        machine.screenshot("maximised")
        button("three", 1)
        wait_for("three to be back in its place", lambda: box("three") == before)

    with subtest("a double click on the title bar does the same"):
        x, y, width, _ = before
        click(x + width / 3, y - 16)
        machine.send_monitor_command("mouse_button 1")
        machine.send_monitor_command("mouse_button 0")
        wait_for("three to be maximised", lambda: box("three")[2] > area["width"] * 0.9)

    with subtest("another window can lie over a maximised one"):
        terminal("four")
        wait_for("four to be in use, and three still maximised", lambda: active() == "four" and windows()["four"]["floating"] and box("three")[2] > area["width"] * 0.9)
        machine.succeed(as_user("pkill -f \"title fou[r]\""))
        wait_for("four to be gone", lambda: "four" not in windows())
        hyprctl("eval \"succubi_windows.restore(hl.get_windows({ title = [[three]] })[1])\"")
        press("meta_l", "down")
        wait_for("three to be back in its place", lambda: box("three") == before)

    with subtest("minimise hides it, and gives the one under it its turn"):
        button("three", 2)
        wait_for("three to be minimised", lambda: windows()["three"]["workspace"]["name"] == "special:minimised-1")
        wait_for("two to be in use", lambda: active() == "two")
        wait_for("the bar to have it", lambda: machine.succeed(as_user("caelestia shell ipc windows minimised")).strip() == "three")
        machine.sleep(5)
        machine.screenshot("minimised")

    with subtest("Hyprland reading its config again changes nothing of it"):
        places = {name: box(name) for name in windows()}
        hyprctl("reload config-only")
        machine.sleep(2)
        no_errors()
        assert places == {name: box(name) for name in windows()}
        assert windows()["three"]["workspace"]["name"] == "special:minimised-1"

    with subtest("its icon in the bar brings it back"):
        # Under the workspaces, whose own height depends on what's in them:
        # the first place down the bar where a click does it.
        def restored() -> bool:
            return windows()["three"]["workspace"]["name"] == "1"
        for y in range(120, 300, 14):
            click(30, y)
            if restored():
                break
        wait_for("three to be back", restored)
        wait_for("three to be in use", lambda: active() == "three")
        assert box("three") == before, f"back at {box('three')}, from {before}"

    with subtest("Super and an arrow puts it on half the screen"):
        press("meta_l", "left")
        wait_for("three on the left", lambda: box("three")[0] < left + 20 and 0.4 < box("three")[2] / area["width"] < 0.5)
        press("meta_l", "right")
        wait_for("three on the right", lambda: box("three")[0] > area["width"] / 2 and 0.4 < box("three")[2] / area["width"] < 0.5)
        machine.screenshot("half")
        press("meta_l", "down")
        wait_for("three to be back in its place", lambda: box("three") == before)

    middle = (area["width"] / 2, area["height"] / 2)
    size = before[2:]

    def on_left(name: str) -> bool:
        return box(name)[0] < left + 20 and 0.4 < box(name)[2] / area["width"] < 0.5

    def on_right(name: str) -> bool:
        return box(name)[0] > area["width"] / 2 and 0.4 < box(name)[2] / area["width"] < 0.5

    with subtest("dragged to the left, it shows where it would go, and goes there once let go of"):
        drag(bar("three"), middle, (left + 5, middle[1]))
        wait_for("where it would go to show", previewed)
        machine.sleep(1)
        machine.screenshot("snap-left")
        assert box("three")[2:] == size, "it has another size before it's let go of"
        drop()
        wait_for("three on the left", lambda: on_left("three"))
        wait_for("the preview to go", lambda: not previewed())
        press("meta_l", "down")
        wait_for("three to be back where it was picked up", lambda: box("three") == before)
        press("meta_l", "left")
        wait_for("three on the left", lambda: on_left("three"))

    with subtest("dragged away from there, it has its own size again, under the pointer"):
        drag(bar("three"), middle)
        assert not previewed()
        drop()
        wait_for("three to have its own size", lambda: box("three")[2:] == size)
        x, y, width, height = box("three")
        assert x < middle[0] < x + width, f"the pointer is at {middle}, and it at {box('three')}"

    with subtest("the right, and the corners, are half the screen as well"):
        drag(bar("three"), middle, (area["width"] - 3, middle[1]))
        drop()
        wait_for("three on the right", lambda: on_right("three"))
        drag(bar("three"), middle, (left + 2, area["height"] - 3))
        drop()
        wait_for("three on the left", lambda: on_left("three"))
        drag(bar("three"), middle, (area["width"] - 2, 2))
        drop()
        wait_for("three on the right", lambda: on_right("three"))

    with subtest("dragged to the top, it's maximised"):
        drag(bar("three"), middle, (middle[0], 1))
        wait_for("where it would go to show", previewed)
        machine.sleep(1)
        machine.screenshot("snap-top")
        drop()
        wait_for("three to be maximised", lambda: box("three")[2] > area["width"] * 0.9)

    with subtest("the shell's dashboard, which opens for a pointer at the top, stays away meanwhile"):
        # It would cover the title bars, and take the next click on one.
        move(middle[0] + 20, 1)
        machine.sleep(2)
        machine.screenshot("after-top")
        x, y, width, _ = box("three")
        drag((middle[0], y - 16), middle)
        drop()
        wait_for("three to have its own size", lambda: box("three")[2:] == size)
        # For a pointer alone it opens as ever.
        move(middle[0], 1)
        machine.sleep(2)
        machine.screenshot("dashboard")
        move(*middle)
        move(middle[0], area["height"] - 200)
        machine.sleep(2)

    with subtest("from side to side, the size it goes back to is still its own"):
        for side, there in ((left + 5, on_left), (area["width"] - 3, on_right)):
            drag(bar("three"), middle, (side, middle[1]))
            drop()
            wait_for("three at the side", lambda there=there: there("three"))
        press("meta_l", "down")
        wait_for("three to have its own size", lambda: box("three")[2:] == size)

    with subtest("dragged there and back in one go, it stays as it is"):
        drag(bar("three"), middle, (left + 5, middle[1]), middle)
        wait_for("no preview", lambda: not previewed())
        drop()
        machine.sleep(1)
        assert box("three")[2:] == size

    with subtest("the next click in it is the app's, press and release"):
        # A terminal that writes down what it hears of the mouse.
        machine.succeed("printf '#!/bin/sh\\nstty raw -echo\\nprintf \"\\\\033[?1000h\\\\033[?1006h\"\\nexec cat >/tmp/clicks\\n' >/tmp/listen; chmod +x /tmp/listen")
        machine.succeed(as_user("setsid kitty -o confirm_os_window_close=0 --title clicked /tmp/listen >/dev/null 2>&1 &"))
        wait_for("it to open", lambda: "clicked" in windows())
        machine.wait_until_succeeds("test -e /tmp/clicks", timeout=20)
        drag(bar("clicked"), middle, (left - 20, middle[1]))
        drop()
        wait_for("it on the left", lambda: on_left("clicked"))
        machine.sleep(1)
        click(left + 300, middle[1])
        wait_for("the press and the release", lambda: machine.succeed("cat -v /tmp/clicks").strip()[-1:] == "m")
        machine.succeed(as_user("pkill -f \"title clicke[d]\""))
        wait_for("it to be gone", lambda: "clicked" not in windows())
        # The pointer is over the bare desktop here.
        wait_for("the one used before it to be in use", lambda: active() == "three")

    with subtest("dragged with Super held, by anywhere in it, it goes to the side too"):
        x, y, width, height = box("three")
        key("meta_l", True)
        drag((x + width / 2, y + height / 2), middle, (left + 5, middle[1]))
        drop()
        key("meta_l", False)
        wait_for("three on the left", lambda: on_left("three"))
        press("meta_l", "down")
        wait_for("three to have its own size", lambda: box("three")[2:] == size)
        no_errors()

    with subtest("Alt+Tab goes to the window used before, and back"):
        press("alt", "tab")
        wait_for("two to be in use", lambda: active() == "two")
        press("alt", "tab")
        wait_for("three to be in use", lambda: active() == "three")

    with subtest("a Tab that's held a while is still one"):
        for name in ("two", "three"):
            key("alt", True)
            key("tab", True)
            machine.sleep(1)
            key("tab", False)
            key("alt", False)
            wait_for(f"{name} to be in use", lambda name=name: active() == name)

    with subtest("Alt held, each Tab goes one further, and it goes there once Alt is let go"):
        key("alt", True)
        tap("tab")
        tap("tab")
        machine.sleep(2)
        machine.screenshot("switcher")
        assert active() == "three", f"{active()} is in use with Alt still held"
        wait_for("the list to show", lambda: "caelestia-window-switcher" in hyprctl("layers"))
        key("alt", False)
        wait_for("one to be in use", lambda: active() == "one")
        wait_for("the list to go", lambda: "caelestia-window-switcher" not in hyprctl("layers"))

    with subtest("Alt+Tab brings back a minimised window"):
        press("meta_l", "down")
        wait_for("one to be minimised", lambda: windows()["one"]["workspace"]["name"] == "special:minimised-1")
        press("alt", "tab")
        wait_for("one to be back", lambda: windows()["one"]["workspace"]["name"] == "1" and active() == "one")

    with subtest("an app's own maximise is the same as the button's, and real fullscreen is left alone"):
        was = box("one")
        maximise = "eval \"hl.dispatch(hl.dsp.window.fullscreen({ mode = [[maximized]] }))\""
        hyprctl(maximise)
        wait_for("one to be maximised as the button does it", lambda: windows()["one"]["fullscreen"] == 0 and box("one")[2] > area["width"] * 0.9)
        hyprctl(maximise)
        wait_for("one to be back in its place", lambda: box("one") == was)
        press("meta_l", "f")
        wait_for("one to have the whole screen", lambda: windows()["one"]["fullscreen"] == 2 and box("one") == (0, 0, area["width"], area["height"]))
        press("meta_l", "f")
        wait_for("one to be back in its place", lambda: windows()["one"]["fullscreen"] == 0 and box("one") == was)

    with subtest("an app with a title bar of its own gets no second one"):
        terminal("browser", of="zen")
        press("meta_l", "up")
        wait_for("it to be maximised up to the top", lambda: box("browser")[2] > area["width"] * 0.9 and box("browser")[1] < top + 20)
        machine.sleep(2)
        machine.screenshot("own-bar")
        press("alt", "f4")
        wait_for("it to be gone", lambda: "browser" not in windows())
        wait_for("one to be in use", lambda: active() == "one")

    with subtest("Discord draws its own title bar too"):
        terminal("discord", of="vesktop")
        press("meta_l", "up")
        wait_for("it to be maximised up to the top", lambda: box("discord")[2] > area["width"] * 0.9 and box("discord")[1] < top + 20)
        press("alt", "f4")
        wait_for("it to be gone", lambda: "discord" not in windows())

    with subtest("an X11 app is dragged by its own title bar, as Steam's is"):
        machine.succeed(as_user("DISPLAY=:0 setsid ${ownBar}/bin/x11-own-bar >/tmp/own-bar.log 2>&1 &"))
        wait_for("it to open", lambda: "own" in windows())
        assert windows()["own"]["xwayland"]
        machine.sleep(1)
        own = box("own")
        drag((own[0] + 200, own[1] + 15), middle)
        drop()
        wait_for("it to have moved", lambda: abs(box("own")[0] + 200 - middle[0]) < 20 and box("own")[2:] == own[2:])
        drag((box("own")[0] + 200, box("own")[1] + 15), middle, (left + 5, middle[1]))
        wait_for("where it would go to show", previewed)
        drop()
        wait_for("it on the left", lambda: on_left("own"))
        machine.screenshot("own-bar-x11")
        press("alt", "f4")
        wait_for("it to be gone", lambda: "own" not in windows())
        wait_for("one to be in use", lambda: active() == "one")

    with subtest("something else going to a minimised window brings it back"):
        press("meta_l", "down")
        wait_for("one to be minimised", lambda: windows()["one"]["workspace"]["name"] == "special:minimised-1")
        hyprctl("eval \"hl.dispatch(hl.dsp.focus({ window = hl.get_windows({ title = [[one]] })[1] }))\"")
        wait_for("one to be back", lambda: windows()["one"]["workspace"]["name"] == "1" and active() == "one")

    with subtest("close closes it"):
        button("one", 0)
        wait_for("one to be gone", lambda: "one" not in windows())

    with subtest("switched off, they are tiles again, the minimised one too"):
        hyprctl("eval \"succubi_windows.minimise(hl.get_windows({ title = [[two]] })[1])\"")
        wait_for("two to be minimised", lambda: windows()["two"]["workspace"]["name"] == "special:minimised-1")
        layout("tiles")
        wait_for("both to be tiles", lambda: all(not w["floating"] and w["workspace"]["name"] == "1" for w in windows().values()))
        # Still loaded, and with nothing to see of it.
        assert "hyprbars" in hyprctl("plugin list")
        wait_for("no room left for a title bar", lambda: all(w["at"][1] < top + 32 for w in windows().values()))
        assert not any("succubi" in tag for w in windows().values() for tag in w["tags"]), "a tag was left on a window"
        machine.sleep(1)
        machine.screenshot("tiles")
        tile_dragged()
        wait_for("both to be tiles still", lambda: all(not w["floating"] for w in windows().values()))

    with subtest("on and off again: what's dragged snaps, and then doesn't"):
        # Taken out of Hyprland each time, what was left of the plugin took the
        # whole session down.
        for _ in range(2):
            layout("floating")
            wait_for("both to float", lambda: all(w["floating"] for w in windows().values()))
            wait_for("two to have room for its title bar", lambda: box("two")[1] >= top + 32)
            machine.sleep(1)
            hyprctl("eval \"succubi_windows.restore(hl.get_windows({ title = [[two]] })[1])\"")
            drag(bar("two"), middle, (left + 5, middle[1]))
            drop()
            wait_for("two on the left", lambda: on_left("two"))
            layout("tiles")
            wait_for("both to be tiles", lambda: all(not w["floating"] for w in windows().values()))
            tile_dragged()
        terminal("after")
        assert not windows()["after"]["floating"]
        assert machine.succeed(compositor) == started_as, "Hyprland was started again"

    with subtest("an update that brings another build of the plugin waits for the next login"):
        # Another file with the same in it, as this session's was replaced.
        # Put in place of the one that's loaded, it crashed Hyprland.
        config = machine.succeed(as_user("grep -RlE libhyprbars ~/.config/hypr ~/.config/caelestia 2>/dev/null | head -1")).strip()
        assert config, "the config that names the plugin wasn't found"
        was = machine.succeed(f"grep -oE '/nix/store/[^\" ]*/libhyprbars.so' {config} | head -1").strip()
        machine.succeed(f"readlink -f {config} >/tmp/config; sed 's|{was}|${otherBuild}/lib/libhyprbars.so|' $(cat /tmp/config) >/tmp/new; rm {config}; install -o ${user} -m 0644 /tmp/new {config}")
        for style in ("floating", "tiles", "floating", "tiles"):
            layout(style)
            machine.sleep(1)
            terminal(f"updated-{style}-{len(windows())}")
        assert "${otherBuild}" not in machine.succeed("cat /proc/$(pgrep -u ${user} -x '\\.?Hyprland(-wrapp)?' | head -1)/maps"), "the other build was loaded"
        assert machine.succeed(compositor) == started_as, "Hyprland was started again"
        press("alt", "tab")
        machine.succeed("pgrep -u ${user} -x '\\.?Hyprland(-wrapp)?'")
  '';
}
