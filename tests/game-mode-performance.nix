{ pkgs, host }:

# What the shell and Hyprland cost with game mode off, on, and on with the
# round corners kept, in a VM with the real Hyprland. The VM has no graphics
# card, so all of the drawing is done by the processor, and the processor
# time of the two programs is what it cost.
#
#   nix build .#checks.x86_64-linux.game-mode-performance -L
#
# The same work each time: a drawer opened and closed over a window, a
# fixed number of times. It isn't what a graphics card would take, but
# what's more work for one is more work for the other. The numbers are
# printed, and in ./result/costs.json. A shared runner's times swing, so
# only large differences fail the test.
#
# `host` is the core of the example desktop (flake.nix's machineParts).
pkgs.testers.runNixOSTest {
  name = "game-mode-performance";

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
    import base64
    import json
    import os
    import statistics

    TOGGLES = 16
    ROUNDS = 3

    def as_user(command: str) -> str:
        return (f"su ${user} -s /bin/sh -c 'export XDG_RUNTIME_DIR=/run/user/$(id -u ${user}); "
                f"export PATH=/etc/profiles/per-user/${user}/bin:$PATH; "
                f"export HYPRLAND_INSTANCE_SIGNATURE=$(ls $XDG_RUNTIME_DIR/hypr | head -n 1); "
                f"export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus; "
                f"export WAYLAND_DISPLAY=$(basename $(ls $XDG_RUNTIME_DIR/wayland-* | grep -v lock | head -n 1)); {command}'")

    def shell(call: str) -> str:
        return as_user(f"caelestia shell ipc {call}")

    def settle() -> None:
        # Until the two of them use next to nothing for two seconds.
        for _ in range(20):
            before = ticks()
            machine.succeed("sleep 2")
            if sum(ticks().values()) - sum(before.values()) < 12:
                return
        print("never quite still: measuring anyway")

    def ticks() -> dict[str, int]:
        # Hundredths of a second of processor time so far, all threads.
        out = machine.succeed(f"for p in {hyprland} {quickshell}; do sed 's/.*) //' /proc/$p/stat | cut -d' ' -f12,13; done").split()
        n = [int(x) for x in out]
        return {"hyprland": n[0] + n[1], "shell": n[2] + n[3]}

    def cost() -> dict[str, float]:
        before = ticks()
        machine.succeed(as_user(
            f"for i in $(seq {TOGGLES}); do caelestia shell ipc drawers toggle dashboard >/dev/null; sleep 0.4; done"))
        after = ticks()
        return {name: (after[name] - before[name]) / 100 for name in after}

    def idle() -> dict[str, float]:
        before = ticks()
        machine.succeed("sleep 5")
        after = ticks()
        return {name: (after[name] - before[name]) / 100 for name in after}

    ROUND_OPTIONS = {
        "animations:enabled": 0, "decoration:shadow:enabled": 0, "decoration:blur:enabled": 0, "general:gaps_in": 0,
        "general:gaps_out": 0, "general:border_size": 1, "general:allow_tearing": 1,
    }

    def options(value: dict | None) -> None:
        change = "del(.utilities.gameMode)" if value is None else f".utilities.gameMode.options = {json.dumps(value)}"
        machine.succeed(f"${pkgs.jq}/bin/jq '{change}' {config} > /tmp/shell.json && cat /tmp/shell.json > {config}")

    def left_edges() -> set[int]:
        # Where the open dashboard starts, in each line of a strip with its
        # lower left corner: one place when that corner is square.
        width, height = 120, 160
        data = base64.b64decode(machine.succeed(as_user(f"${pkgs.grim}/bin/grim -g \"520,440 {width}x{height}\" -t ppm - | base64 -w0")))[-width * height * 3:]
        rows = [[data[(y * width + x) * 3:(y * width + x) * 3 + 3] for x in range(width)] for y in range(height)]
        panel = rows[0][35]
        assert panel != rows[0][0], "the dashboard isn't where this test looks for it"
        return {row.index(panel) for row in rows if panel in row}

    def mode(name: str) -> None:
        machine.succeed(shell("gameMode disable"))
        machine.succeed("sleep 1")
        options(ROUND_OPTIONS if name == "game mode, round" else None)
        machine.succeed("sleep 2")
        if name != "off":
            machine.succeed(shell("gameMode enable"))
        settle()

    machine.wait_for_unit("graphical.target")
    machine.wait_until_succeeds("pgrep -u ${user} -x '\\.?Hyprland(-wrapp)?'", timeout=180)
    machine.wait_until_succeeds(as_user("hyprctl layers | grep -q caelestia-drawers"), timeout=180)
    config = "/home/${user}/.config/caelestia/shell.json"
    machine.wait_until_succeeds(shell("drawers list"), timeout=60)
    hyprland = machine.succeed("pgrep -u ${user} -x '\\.?Hyprland(-wrapp)?' | head -n 1").strip()
    quickshell = machine.succeed("pgrep -u ${user} -f 'bin/quickshell' | head -n 1").strip()
    machine.succeed(as_user("setsid kitty -o confirm_os_window_close=0 sleep 100000 >/dev/null 2>&1 &"))
    machine.wait_until_succeeds(as_user("hyprctl clients | grep -q kitty"), timeout=60)

    # One after the other, over again, so that a slow moment of the
    # computer's isn't all in one of them.
    names = ["off", "game mode, round", "game mode"]
    taken: dict[str, list[dict[str, float]]] = {name: [] for name in names}
    still: dict[str, dict[str, float]] = {}
    edges: dict[str, set[int]] = {}
    for turn in range(ROUNDS):
        for name in names:
            # Once is enough of the one that's many times the others.
            if turn > 0 and name == "off":
                continue
            mode(name)
            if turn == 0:
                still[name] = idle()
                machine.succeed(shell("drawers toggle dashboard"))
                machine.succeed("sleep 2")
                machine.screenshot(name.replace(", ", "-").replace(" ", "-"))
                edges[name] = left_edges()
                machine.succeed(shell("drawers toggle dashboard"))
                settle()
            taken[name].append(cost())

    def median(name: str, of: tuple[str, ...]) -> float:
        return statistics.median(sum(run[who] for who in of) for run in taken[name])

    costs = {
        name: {"shell": median(name, ("shell",)), "hyprland": median(name, ("hyprland",)), "total": median(name, ("shell", "hyprland"))}
        for name in names
    }
    with open(os.path.join(os.environ.get("out", os.getcwd()), "costs.json"), "w") as f:
        json.dump({"costs": costs, "each time": taken, "idle for 5 s": still}, f, indent=1)
    for name, c in costs.items():
        print(f"COST {name}: shell {c['shell']:.2f} s, Hyprland {c['hyprland']:.2f} s, total {c['total']:.2f} s; each time {[round(r['shell'] + r['hyprland'], 2) for r in taken[name]]}; idle for 5 s {still[name]}")

    same = machine.succeed(f"kill -0 {hyprland} {quickshell} && echo yes").strip()
    assert same == "yes", "the shell or Hyprland started again while it was measured"
    # The panels are square like the frame they hang from, and only then.
    assert len(edges["game mode"]) == 1, f"the dashboard's corner isn't square in game mode: it starts at {sorted(edges['game mode'])}"
    assert len(edges["game mode, round"]) > 1, "the dashboard's corner is square where the corners are kept round"
    # About a thirteenth, and two thirds, when this was written.
    assert costs["game mode"]["total"] < costs["off"]["total"] / 3, "game mode saves less than two thirds of the drawing"
    assert costs["game mode"]["shell"] < costs["game mode, round"]["shell"] * 0.9, "square corners cost the shell as much as round ones"
  '';
}
