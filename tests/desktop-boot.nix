{ pkgs, host }:

# The desktop's boot test: the example desktop with every module on
# (flake.nix's `everything`), booted in a VM, has to get all the way to
# the caelestia shell on screen, with no failed systemd units on the way. A flake input bump (nixpkgs, Hyprland, caelestia, ...)
# can build fine and still leave the desktop at a black screen: a service
# that no longer starts, Hyprland refusing the config, the shell crashing
# at startup. This catches those before the bump is merged, instead of on
# the next `deploy`.
#
#   nix build .#checks.x86_64-linux.desktop-boot -L
#
# runs it from a checkout (docs/deploying.md). The screenshots it takes
# end up in ./result.
#
# `host` is that machine's specialArgs and module list from flake.nix
# (machineParts), so the VM boots the very modules a machine with
# everything on is built from. The overrides below only swap out what a VM
# can't have: the real disk, the GPU, the boot splash, and an age key of
# its owner's.
pkgs.testers.runNixOSTest {
  name = "desktop-boot";

  node.specialArgs = host.specialArgs;
  # The desktop's modules set nixpkgs options of their own (unfree
  # packages, overlays). By default a test hands every machine one shared,
  # read-only nixpkgs, which would refuse them; this gives the VM its own,
  # set up by its config as on a real machine.
  node.pkgsReadOnly = false;

  nodes.machine = { config, lib, ... }: {
    imports = host.modules;

    # --- The VM itself ---
    # A desktop loads a lot at login (Hyprland, the shell, the user's
    # services). A GitHub runner has 16 GB and 4 cores.
    virtualisation.memorySize = 6144;
    virtualisation.cores = 4;
    # The root disk is a fresh, sparse image every run: only what the boot
    # writes takes up room. The Nix store comes from the host.
    virtualisation.diskSize = 8192;

    # A display Hyprland can run on. QEMU's default card (-vga std) has no
    # DRM device for a Wayland compositor to drive; virtio-gpu has one. With
    # no 3D on the host (a CI runner has no GPU), Mesa renders in software
    # (llvmpipe), which is enough for Hyprland and the shell. nixpkgs' own
    # Sway test does the same.
    virtualisation.qemu.options = [
      "-vga none" "-device virtio-gpu-pci,xres=1920,yres=1080"
      # A sound card whose sound goes nowhere: the soundboard plays
      # nothing on a machine with no speakers at all.
      "-audiodev none,id=nowhere" "-device intel-hda" "-device hda-duplex,audiodev=nowhere"
    ];

    # No internet, wherever the test runs. Inside `nix build` the sandbox
    # already cuts it off, but GitHub runs the test's driver directly
    # (check.yml), where QEMU would otherwise hand the VM the runner's
    # connection. The same boot either way, and one that doesn't depend on
    # what's up on the internet that day.
    virtualisation.restrictNetwork = true;

    # /home is snapshotted hourly on a real machine (system/snapshots.nix),
    # where it's a btrfs subvolume. The VM's isn't, so a snapshot or the
    # cleanup would fail, and only in a run that crosses the hour or lasts
    # past ten minutes: a test that fails now and then for nothing.
    systemd.timers.snapper-timeline.enable = false;
    systemd.timers.snapper-cleanup.enable = false;

    # A check a config repo adds to the health icon (succubios.health.checks,
    # system/disk-health.nix): no machine in this repo has one, and the
    # script that runs them is only written, and linted, where there is one.
    succubios.health.checks = [
      "${pkgs.writeShellScript "example-check" "printf 'Example\\tok\\tAll fine here\\n'"}"
    ];

    # --- Disk ---
    # disko describes a real machine's disk: LUKS, btrfs subvolumes, a
    # swapfile (system/disko.nix). None of it exists in the VM, which
    # mounts its own image and the host's store instead. This drops
    # everything disko adds to the config (fileSystems, swap, the LUKS
    # device the initrd would wait for).
    disko.enableConfig = false;

    # --- Boot splash ---
    # Plymouth only draws the splash and the LUKS prompt (system/boot.nix),
    # and the VM has no LUKS. Left on, it holds the display until it quits,
    # which in a VM with no real GPU can race greetd for the console.
    boot.plymouth.enable = lib.mkForce false;

    # --- Secrets ---
    # A real machine's sops secrets are in its config repo
    # (secrets/secrets.yaml), encrypted for its owner's age key. Rather
    # than leave out the modules that need them (ProtonVPN), which would
    # test a different desktop, every secret is stubbed:
    # tests/secrets/secrets.yaml has made-up values under the same names,
    # encrypted for a key made for this test,
    # tests/secrets/test-age-key.txt. That key is public on purpose and
    # protects nothing. So sops-nix decrypts at boot as on a real machine,
    # and the services that read the secrets start as they would there
    # (the made-up WireGuard tunnel comes up; it just never reaches
    # anything).
    #
    # The key goes where the real one lives (sops.age.keyFile,
    # /var/lib/sops-nix/key.txt), copied there just before sops-nix's own
    # activation step decrypts: sops-nix refuses a key file in the Nix
    # store, which anyone can read.
    system.activationScripts.bootTestAgeKey = ''
      install -D -m 0400 ${./secrets/test-age-key.txt} ${config.sops.age.keyFile}
    '';
    system.activationScripts.setupSecrets.deps = [ "bootTestAgeKey" ];

    # flake.nix already points the machine's secrets file at the made-up
    # one. A secret added to a module later with a file of its own would
    # point at one that isn't there. This says so at build time, with what
    # to do, instead of as a failed unit.
    assertions = [{
      assertion = lib.all (secret: secret.sopsFile == ./secrets/secrets.yaml) (lib.attrValues config.sops.secrets);
      message = ''
        The boot test (tests/desktop-boot.nix) has no stub for the sops secret(s)
        ${toString (lib.attrNames (lib.filterAttrs (_: secret: secret.sopsFile != ./secrets/secrets.yaml) config.sops.secrets))}.
        Point each one's sopsFile at tests/secrets/secrets.yaml there, and add it to that file (see the comment there).
      '';
    }];
  };

  testScript = { nodes, ... }: let
    user = host.specialArgs.username;
    gvfs = nodes.machine.services.gvfs.package;
    # An AppImage to run: appimagetool, the one nixpkgs tests appimage-run
    # with. A command-line program, so what it prints tells that it ran.
    sampleAppImage = pkgs.fetchurl {
      url = "https://github.com/AppImage/AppImageKit/releases/download/12/appimagetool-x86_64.AppImage";
      sha256 = "04ws94q71bwskmhizhwmaf41ma4wabvfgjgkagr8wf3vakgv866r";
    };
    # A sound for the soundboard, long enough to still be playing when
    # the test looks.
    tone = pkgs.runCommand "tone.wav" { nativeBuildInputs = [ pkgs.sox ]; } ''
      sox -n -r 48000 -c 2 -t wav $out synth 120 sine 440
    '';
    # The wallpaper the machine names, in colours nothing like the OS's
    # own.
    theirs = pkgs.runCommand "theirs.jpg" { nativeBuildInputs = [ pkgs.imagemagick ]; } ''
      magick -size 1920x1080 gradient:'#8a1c1c'-'#e8a33a' $out
    '';
  in ''
    # Units that can't work in a VM, and why. Anything else that fails, at
    # boot or in the user's session ("user:<unit>"), fails the test.
    allowed_failures = {
        "smartd.service":
            "smartd watches the disk's SMART health, and the VM's virtual disk has none: "
            "it exits saying there's nothing to monitor (system/disk-health.nix).",
        "nixvirt.service":
            "Defines the Windows VM and its network in libvirt (virtualisation/windows-vm.nix), "
            "which don't always come up inside this test's own VM.",
        "flatpak-managed-install.service":
            "Installs the system Flatpaks from Flathub (desktop/flatpak.nix), and the VM has no internet.",
    }

    def failed_units(user_units: bool) -> set[str]:
        command = "systemctl list-units --failed --plain --no-legend"
        if user_units:
            command = "systemctl --user --machine=${user}@ list-units --failed --plain --no-legend"
        out = machine.succeed(command)
        return {line.split()[0] for line in out.splitlines() if line.strip()}

    def check_no_failed_units():
        failed = failed_units(False) | {f"user:{unit}" for unit in failed_units(True)}
        # Each failed unit's last log lines, to see why without rerunning.
        for unit in sorted(failed):
            if unit.startswith("user:"):
                machine.execute(f"journalctl --no-pager -b -n 40 _UID=$(id -u ${user}) --user-unit {unit.removeprefix('user:')} >&2")
            else:
                machine.execute(f"journalctl --no-pager -b -n 40 -u {unit} >&2")
        unexpected = sorted(failed - allowed_failures.keys())
        assert not unexpected, f"failed units: {unexpected}"

    def hyprctl(command: str) -> str:
        # As the user, for the first (only) Hyprland instance.
        return f"su ${user} -c 'XDG_RUNTIME_DIR=/run/user/$(id -u ${user}) hyprctl -i 0 {command}'"

    def as_user(command: str) -> str:
        # In the user's session. In sh: the user's own shell is fish.
        return (f"su ${user} -s /bin/sh -c 'export XDG_RUNTIME_DIR=/run/user/$(id -u ${user}); "
                f"export PATH=/etc/profiles/per-user/${user}/bin:$PATH; "
                f"export WAYLAND_DISPLAY=$(basename $(ls $XDG_RUNTIME_DIR/wayland-* | grep -v lock | head -n 1)); {command}'")

    machine.start()

    try:
        with subtest("the system boots to the graphical target"):
            machine.wait_for_unit("multi-user.target")
            machine.wait_for_unit("graphical.target")

        with subtest("greetd logs the user in and starts Hyprland"):
            machine.wait_for_unit("greetd.service")
            # Hyprland's binary is wrapped: its process is .Hyprland-wrapped,
            # cut to 15 characters.
            machine.wait_until_succeeds("pgrep -u ${user} -x '\\.?Hyprland(-wrapp)?'", timeout=180)
            # It answers on its socket: up, with the config loaded.
            machine.wait_until_succeeds(hyprctl("version"), timeout=120)

        with subtest("the caelestia shell starts, and stays up"):
            # The dots' execs.lua runs `caelestia shell start -d`, which starts
            # quickshell with the shell's config.
            machine.wait_until_succeeds("pgrep -u ${user} -f quickshell", timeout=180)
            # And it's on screen: its bar and panels are layer surfaces,
            # each named caelestia-<something>.
            machine.wait_until_succeeds(f"{hyprctl('layers')} | grep -q caelestia", timeout=120)
            first = machine.succeed("pgrep -u ${user} -f quickshell | sort").split()
            # Crashes tend to come a few seconds in: a QML error once the
            # services it talks to answer, or a crash drawing the first
            # frame. The same processes a minute later means it stayed up.
            machine.sleep(60)
            second = machine.succeed("pgrep -u ${user} -f quickshell | sort").split()
            assert first == second, f"quickshell restarted or exited: {first} -> {second}"
            machine.screenshot("desktop")

        with subtest("no failed units"):
            # Let the boot and the login settle first: a unit still
            # starting could fail right after the check otherwise.
            machine.wait_until_succeeds("systemctl list-jobs --no-legend | wc -l | grep -qx 0", timeout=300)
            check_no_failed_units()

        with subtest("udev leaves the VPN tunnel's interface alone"):
            # The rule that sets IPv6 temporary addresses on every new
            # interface ran for the tunnel's too, and logged a failure when
            # the tunnel had already moved into its namespace: only on some
            # starts, so what udev would run is asked instead of waited for
            # (network/protonvpn.nix). Another interface still gets it.
            # Both are made out here, the tunnel's own being in the
            # namespace.
            #
            # Only the list at the end is what would run: above it, each
            # rule is shown as it's read, those a later one replaces too.
            def udev_runs(name: str, kind: str) -> str:
                machine.succeed(f"ip link add {name} type {kind}")
                out = machine.succeed(f"udevadm test --action=add /sys/class/net/{name} 2>&1")
                machine.succeed(f"ip link del {name}")
                assert "Queued commands:" in out, f"udevadm test has no list of what it would run:\n{out}"
                return out.split("Queued commands:")[1]

            other = udev_runs("other0", "dummy")
            assert "ipv6/conf/other0/use_tempaddr" in other, f"the IPv6 privacy rule isn't among what udev runs, so this test proves nothing:\n{other}"
            tunnel = udev_runs("protonvpn", "wireguard")
            assert "use_tempaddr" not in tunnel, f"udev still sets temporary addresses on the tunnel:\n{tunnel}"
            assert "systemd-sysctl" in tunnel, f"systemd's own rule no longer runs for the tunnel:\n{tunnel}"

        with subtest("a new install's colours are made from its wallpaper"):
            # The first login picks the wallpaper (home/hyprland.nix), and
            # the scheme a new install starts with is "dynamic-hard", the
            # one made from the wallpaper on near-black surfaces
            # (home/caelestia.nix). The CLI's own default is "caelestia",
            # which stays whatever the wallpaper is: the desktop would
            # never follow it.
            state = machine.succeed("getent passwd ${user} | cut -d: -f6").strip() + "/.local/state/caelestia"
            machine.wait_until_succeeds(f"test -s {state}/wallpaper/path.txt", timeout=120)
            machine.wait_until_succeeds(f"${pkgs.jq}/bin/jq -e '.name == \"dynamic-hard\"' {state}/scheme.json", timeout=120)
            # And they're the wallpaper's, not that default's: the CLI sets
            # it in a home of its own, to know its colour.
            held = "env -i HOME=/tmp/held XDG_RUNTIME_DIR=/tmp/held XDG_STATE_HOME=/tmp/held/state"
            machine.succeed(f"mkdir -p /tmp/held && {held} /etc/profiles/per-user/${user}/bin/caelestia scheme set -n caelestia -m dark")
            placeholder = machine.succeed("${pkgs.jq}/bin/jq -er 'select(.name == \"caelestia\") | .colours.primary' /tmp/held/state/caelestia/scheme.json").strip()
            machine.wait_until_succeeds(f"${pkgs.jq}/bin/jq -e --arg held {placeholder} '.colours.primary != $held' {state}/scheme.json", timeout=120)

        with subtest("the OS's wallpaper stands in until the one the machine names is there"):
            # This machine names theirs.jpg (flake.nix says so, where it
            # hands the machine to this test), which nothing has brought
            # yet. Left with no wallpaper, it showed the shell's fallback
            # picture and kept the placeholder colours until the file
            # came and the session was started again. The OS's own stands
            # in (home/first-wallpaper.nix): that's what the colours above
            # were made from.
            home = machine.succeed("getent passwd ${user} | cut -d: -f6").strip()
            walls = f"{home}/Pictures/Wallpapers"
            mark = f"{home}/.local/state/succubios/wallpaper-stand-in"
            machine.succeed(f"test \"$(readlink -f \"$(cat {state}/wallpaper/path.txt)\")\" = \"$(readlink -f {walls}/succubios.png)\"")
            machine.wait_until_succeeds(f"test -e {mark}", timeout=60)
            stood_in = machine.succeed(f"${pkgs.jq}/bin/jq -r .colours.primary {state}/scheme.json").strip()

            # (Once the first pick is done with its colours: a sync comes
            # minutes after a login, not during it.)
            machine.wait_until_fails("pgrep -f '[c]aelestia wallpaper'", timeout=120)
            # Their wallpaper arrives, and what brought it has the pick
            # run (system/nix.nix's succubi-sync does, after a sync).
            machine.succeed(f"install -o ${user} -m 0644 ${theirs} {walls}/theirs.jpg")
            machine.succeed(as_user("succubi-first-wallpaper"))
            machine.wait_until_succeeds(f"test \"$(cat {state}/wallpaper/path.txt)\" = {walls}/theirs.jpg", timeout=120)
            machine.succeed(f"test ! -e {mark}")
            # The colours follow it.
            machine.wait_until_succeeds(f"${pkgs.jq}/bin/jq -e --arg before {stood_in} '.name == \"dynamic-hard\" and .colours.primary != $before' {state}/scheme.json", timeout=120)
            machine.screenshot("their-wallpaper")

        with subtest("the shell's transparency is off in game mode"):
            # The shell's transparency (Wallpaper & style) is drawn over
            # blur, which game mode turns off: left on, the bar and the
            # panels showed what's behind them through their text. A
            # pixel of the bar's edge tells: its own colour when opaque,
            # mixed with what's behind when not.
            def bar_pixel() -> str:
                return machine.succeed(as_user('${pkgs.grim}/bin/grim -g "2,700 1x1" -t ppm - | tail -c 3 | od -An -tx1')).strip()

            def wait_for_bar_pixel(expected: str, same: bool):
                def check(_) -> bool:
                    return (bar_pixel() == expected) == same
                with machine.nested(f"waiting for the bar's pixel to {'be' if same else 'differ from'} {expected}"):
                    retry(check, timeout_seconds=60)

            def set_transparency(enabled: str):
                machine.succeed(as_user(
                    f"f=$HOME/.config/caelestia/shell.json; ${pkgs.jq}/bin/jq \".appearance.transparency.enabled = {enabled}\" $f > $f.new && mv $f.new $f"))

            opaque = bar_pixel()
            set_transparency("true")
            wait_for_bar_pixel(opaque, same=False)
            machine.screenshot("transparent")

            machine.succeed(as_user("caelestia shell ipc gameMode enable"))
            wait_for_bar_pixel(opaque, same=True)
            machine.screenshot("game-mode")

            # And back with game mode off: the setting was left alone.
            machine.succeed(as_user("caelestia shell ipc gameMode disable"))
            wait_for_bar_pixel(opaque, same=False)

        with subtest("the desktop's clock, one of the Fun page's extras, is off in game mode"):
            def middle() -> str:
                # Where the clock is put: the corner it has on a new
                # install changes with game mode by itself, the frame's
                # corners and the messages among it.
                return machine.succeed(as_user("${pkgs.grim}/bin/grim -g \"710,430 500x220\" -t ppm - | sha256sum")).strip()

            def wait_for_clock(expected: str, same: bool) -> None:
                def check(_) -> bool:
                    return (middle() == expected) == same
                with machine.nested(f"waiting for the clock to be {'gone' if same else 'there'}"):
                    retry(check, timeout_seconds=60)

            def set_clock(enabled: str) -> None:
                machine.succeed(as_user(
                    f"f=$HOME/.config/caelestia/shell.json; ${pkgs.jq}/bin/jq \".background.desktopClock = {{enabled: {enabled}, position: \\\"middle-center\\\"}}\" $f > $f.new && mv $f.new $f"))

            # As a new install has them, for the effects' test below.
            fun = "[.background.desktopClock.enabled, .background.desktopClock.position, .background.desktopClock.scale, .background.desktopClock.background.enabled, .background.visualiser.enabled, .background.visualiser.autoHide, .background.wallpaperTransition, .lock.useWallpaper]"
            import json
            new_install = json.loads(machine.succeed(f"${pkgs.jq}/bin/jq -c '{fun}' /home/${user}/.config/caelestia/shell.json"))

            without = middle()
            set_clock("true")
            wait_for_clock(without, same=False)
            machine.screenshot("clock")
            machine.succeed(as_user("caelestia shell ipc gameMode enable"))
            wait_for_clock(without, same=True)
            machine.succeed(as_user("caelestia shell ipc gameMode disable"))
            wait_for_clock(without, same=False)
            set_clock("false")
            wait_for_clock(without, same=True)

        with subtest("a monitor that goes away doesn't crash the shell"):
            # With the clock's background on, which shows the wallpaper
            # blurred, the first one to go did
            # (home/caelestia-quickshell/window-references.patch).
            reports = "ls /home/${user}/.cache/quickshell/crashes/*/report.txt"
            machine.fail(reports)
            machine.succeed(as_user(
                "f=$HOME/.config/caelestia/shell.json; ${pkgs.jq}/bin/jq \".background.desktopClock = {enabled: true, position: \\\"middle-center\\\", background: {enabled: true}}\" $f > $f.new && mv $f.new $f"))
            wait_for_clock(without, same=False)
            wallpapers = hyprctl("layers") + " | grep -c caelestia-background"
            for _ in range(4):
                machine.succeed(hyprctl("output create headless SECOND"))
                machine.wait_until_succeeds(f"test $({wallpapers}) = 2", timeout=60)
                machine.sleep(2)
                machine.succeed(hyprctl("output remove SECOND"))
                machine.wait_until_succeeds(f"test $({wallpapers}) = 1", timeout=60)
                machine.sleep(3)
                crashed, report = machine.execute(f"{reports} && cat $({reports})")
                assert crashed != 0, f"the shell crashed:\n{report}"
            set_clock("false")
            wait_for_clock(without, same=True)

        with subtest("no line the shell is patched with fails"):
            # The shell is patched (home/caelestia.nix) with lines that name
            # things of its own: game mode's state, the config. A name that
            # isn't the file's (RuntimeState through a `State` the file
            # doesn't import as such) leaves the line with no value, and
            # only the shell's log says so: the panels kept the stretch
            # that game mode was to take off, on every machine but the
            # lowMemory ones, whose line doesn't ask. Such a line fails as
            # soon as it's read: "of undefined", or a ReferenceError. (A
            # value that is null for a moment, as the shell's own are while
            # a menu closes, isn't that.)
            logs = "/run/user/$(id -u ${user})/quickshell/by-id/*/log.log"
            machine.succeed(f"ls {logs}")
            failed = machine.succeed(f"cat {logs} | grep -a -E 'ReferenceError|of undefined' | sed 's/^[^@]*//' | sort -u || true").strip()
            assert not failed, f"the shell's log has lines that failed:\n{failed}"

        with subtest("the settings command switches a module and the low-end setting in the machine's own settings"):
            # A config repo of the user's with this machine in it, set up
            # as the OS's example is: what an install leaves in
            # ~/.succubi-os. The command takes the modules and their rules
            # from the OS the system was built from (the installer's
            # script, /etc/succubios/os) and asks nix what the machine's
            # settings say: the real ones, where its own tests have
            # stand-ins (tests/scripts/succubi-settings.bats).
            repo = "/home/${user}/.succubi-os"
            variables = f"{repo}/hosts/{machine.succeed('cat /proc/sys/kernel/hostname').strip()}/variables.nix"
            machine.succeed(
                f"install -d -o ${user} -g users {repo} {repo}/hosts $(dirname {variables})",
                f"${pkgs.jq}/bin/jq 'del(.overridden, .lowMemory, .disabledModules)' /run/current-system/etc/succubios/user.json > {repo}/user.json",
                f"cp /run/current-system/etc/succubios/os/hosts/example/variables.nix {variables}",
                f"chown ${user}:users {repo}/user.json {variables} && chmod 644 {variables}",
            )
            jq = "${pkgs.jq}/bin/jq"
            # Every module that can be left out, and none that can't.
            listed = machine.succeed(as_user("succubi-settings modules --json") + f" | {jq} -c '[(.modules | length > 30), (.modules | map(.key) | index(\"system/boot.nix\")), (.modules[] | select(.key == \"gaming/steam.nix\") | .on)]'").strip()
            assert listed == "[true,null,true]", f"the modules listed: {listed}"
            machine.succeed(as_user("succubi-settings module off gaming/steam"))
            machine.succeed(f"grep -q '^ *\"gaming/steam.nix\"' {variables}")
            machine.succeed(as_user("succubi-settings low-end on"))
            machine.succeed(f"grep -qx '  lowMemory = true;' {variables}")
            # Saved, and not what this system was built with.
            state = machine.succeed(as_user("succubi-settings show --json") + f" | {jq} -c '[.lowMemory, (.disabledModules | index(\"gaming/steam.nix\") != null), (.pending | index(\"lowMemory\") != null), (.pending | index(\"modules\") != null)]'").strip()
            assert state == "[true,true,true,true]", f"what the command says is saved: {state}"
            # And back, the file as it was but for what's on again.
            machine.succeed(as_user("succubi-settings module on gaming/steam"), as_user("succubi-settings low-end off"))
            machine.succeed(f"! grep -q 'gaming/steam.nix' {variables}", f"grep -qx '  lowMemory = false;' {variables}")
            machine.succeed(f"rm -r {repo}")

        with subtest("the pointer's acceleration is the one picked, at once and after Hyprland reads its config again"):
            # `succubi-pointer` (home/pointer.nix), which the utilities
            # panel's toggle runs: the real one and the real Hyprland,
            # where its own tests have stand-ins
            # (tests/scripts/succubi-pointer.bats).
            def accel(profile: str) -> str:
                return hyprctl("getoption input:accel_profile") + f" | grep -qx 'str: {profile}'"

            pointer = "HYPRLAND_INSTANCE_SIGNATURE=$(ls $XDG_RUNTIME_DIR/hypr | head -n 1) succubi-pointer"
            # Adaptive on a new install, and said so in the config: not
            # left to each device's own default.
            machine.succeed(accel("adaptive"))
            picked = machine.succeed(as_user(f"{pointer} toggle")).strip()
            assert picked == "flat", f"the toggle from adaptive gave: {picked}"
            machine.succeed(accel("flat"))
            # A reload starts from the config's own values: the choice is
            # read again.
            machine.succeed(hyprctl("reload config-only"))
            machine.wait_until_succeeds(accel("flat"), timeout=30)
            # What the config gives each touchpad (this machine has none),
            # in the words Hyprland takes.
            took = machine.succeed(hyprctl('eval "hl.device({ name = [[made-up-touchpad]], accel_profile = [[adaptive]] })"')).strip()
            assert took == "ok", f"a touchpad's own setting: {took}"
            picked = machine.succeed(as_user(f"{pointer} set adaptive")).strip()
            assert picked == "adaptive", f"set adaptive gave: {picked}"
            machine.succeed(accel("adaptive"))
            # And the config, the pointer's lines included, read without
            # a complaint.
            errors = machine.succeed(hyprctl("configerrors")).strip()
            assert errors == "", f"Hyprland's config has errors: {errors}"

        with subtest("the windows' effects are the ones picked, and game mode holds them off"):
            # `succubi-effects` (home/effects.nix), which the settings
            # window's Fun page runs, with the real Hyprland: each choice
            # is in effect at once, and nothing of it is left once it's
            # taken back.
            def option(name: str) -> str:
                return machine.succeed(hyprctl(f"getoption {name}")).split("\n")[0].split(": ", 1)[1].strip()

            def effect(name: str, value: str) -> None:
                machine.succeed(as_user(f"HYPRLAND_INSTANCE_SIGNATURE=$(ls $XDG_RUNTIME_DIR/hypr | head -n 1) succubi-effects set {name} {value}"))
                errors = machine.succeed(hyprctl("configerrors")).strip()
                assert errors == "", f"{name} {value}: Hyprland's config has errors: {errors}"

            def wait_for(name: str, wanted: str) -> None:
                machine.wait_until_succeeds(hyprctl(f"getoption {name}") + f" | head -n 1 | grep -qx '[a-z ]*: {wanted}'", timeout=30)

            # A new install starts with two of them, and with the shell's
            # own of the Fun page (home/caelestia.nix).
            picked = machine.succeed(as_user("succubi-effects get")).split("\n")
            assert [line for line in picked if line] == ["glow off", "border gradient", "inactive normal", "wobble gentle", "motion-blur off"], f"the effects of a new install: {picked}"
            wait_for("decoration:wobble:enabled", "true")
            wait_for("general:border_size", "3")
            assert new_install == [True, "top-right", 0.7, True, True, True, "Crosswarp", True], f"the Fun page's on a new install: {new_install}"

            # With none of them, it's all as the dots have it.
            effect("border", "plain")
            effect("wobble", "off")
            looks = ["decoration:glow:enabled", "decoration:shadow:range", "decoration:shadow:color", "general:border_size", "general:col.active_border", "decoration:dim_inactive", "decoration:wobble:enabled", "decoration:wobble:intensity", "decoration:motion_blur:enabled"]
            before = {name: option(name) for name in looks}
            for name in ["decoration:glow:enabled", "decoration:dim_inactive", "decoration:wobble:enabled", "decoration:motion_blur:enabled"]:
                assert before[name] == "false", f"{name} with no effect picked: {before[name]}"

            effect("glow", "inside")
            wait_for("decoration:glow:enabled", "true")
            effect("glow", "around")
            wait_for("decoration:glow:enabled", "false")
            wait_for("decoration:shadow:range", "30")
            effect("border", "gradient")
            wait_for("general:border_size", "3")
            border = option("general:col.active_border").split()
            assert len(border) == 3 and border[2] == "45deg", f"the gradient border: {border}"
            effect("inactive", "see-through")
            effect("inactive", "dimmed")
            wait_for("decoration:dim_inactive", "true")
            effect("wobble", "gentle")
            wait_for("decoration:wobble:enabled", "true")
            assert option("decoration:wobble:intensity") == before["decoration:wobble:intensity"], "gentle isn't Hyprland's own strength"
            effect("wobble", "jelly")
            wait_for("decoration:wobble:intensity", "0[.]90*")
            effect("motion-blur", "on")
            wait_for("decoration:motion_blur:enabled", "true")
            effect("glow", "inside")

            # Game mode, and a reload of the config while it's on.
            held = ["decoration:glow:enabled", "decoration:dim_inactive", "decoration:wobble:enabled", "decoration:motion_blur:enabled"]
            machine.succeed(as_user("caelestia shell ipc gameMode enable"))
            for name in held:
                wait_for(name, "false")
            wait_for("general:col.active_border", before["general:col.active_border"])
            effect("border", "plain")
            for name in held:
                wait_for(name, "false")
            machine.succeed(as_user("caelestia shell ipc gameMode disable"))
            for name in held:
                wait_for(name, "true")

            for name, value in {"glow": "off", "inactive": "normal", "wobble": "off", "motion-blur": "off"}.items():
                effect(name, value)
            for name, value in before.items():
                now = option(name)
                assert now == value, f"{name} with every effect taken back: {now}, not {value}"

        with subtest("recording the screen asks for no password"):
            # The recorder (the utilities panel's "Record screen",
            # `caelestia record`) starts its helper itself when the
            # helper's file has CAP_SYS_ADMIN, and through pkexec, a
            # password prompt at every recording, when it doesn't
            # (desktop/caelestia.nix). The helper it finds is the first in
            # the PATH its own start script sets.
            helper = machine.succeed(as_user("${pkgs.writeShellScript "recorders-helper" ''
              # The start script but for its last line, which starts the
              # recorder: the PATH it would have.
              eval "$(grep -v '^exec ' "$(readlink -f "$(command -v gpu-screen-recorder)")")"
              command -v gsr-kms-server
            ''}")).strip()
            assert helper == "/run/wrappers/bin/gsr-kms-server", f"the helper the recorder starts: {helper}"
            caps = machine.succeed(f"${pkgs.libcap}/bin/getcap {helper}").strip()
            assert "cap_sys_admin" in caps and caps.endswith("ep"), f"the helper's capabilities: {caps}"

        with subtest("a recording's play button opens it in the video player"):
            # The button runs `xdg-open` with the recording (the shell's
            # player when its settings name none, home/caelestia.nix; that
            # the button runs it is tests/utilities-panel.nix). Here: that
            # xdg-open, in this session, starts what plays videos, VLC
            # (home/apps/media.nix).
            def vlc(there: bool = True) -> str:
                test = "any(.[]; .class == \"vlc\")"
                return f"{hyprctl('clients -j')} | ${pkgs.jq}/bin/jq -e '{test if there else test + ' | not'}'"

            machine.succeed(vlc(there=False))
            machine.succeed(f"install -D -o ${user} -m 644 /dev/null {home}/Videos/Recordings/recording_20260101_12-00-00.mp4")
            # Left running: xdg-open stays for as long as the player does.
            machine.succeed(as_user(f"xdg-open {home}/Videos/Recordings/recording_20260101_12-00-00.mp4 >/dev/null 2>&1 &"))
            machine.wait_until_succeeds(vlc(), timeout=60)

            # With a window there: the Fun page's see-through for windows
            # not in use, and game mode, which makes every window opaque.
            window = machine.succeed(f"{hyprctl('clients -j')} | ${pkgs.jq}/bin/jq -r 'first(.[] | select(.class == \"vlc\")) | .address'").strip()

            def wait_for_opacity(prop: str, wanted: str) -> None:
                machine.wait_until_succeeds(hyprctl(f"getprop address:{window} {prop}") + f" | grep -qxE '{wanted}'", timeout=30)

            wait_for_opacity("opacity_inactive", "0[.]95")
            effect("inactive", "see-through")
            wait_for_opacity("opacity_inactive", "0[.]8")
            wait_for_opacity("opacity", "0[.]95")
            machine.succeed(as_user("caelestia shell ipc gameMode enable"))
            wait_for_opacity("opacity_inactive", "1([.]0+)?")
            machine.succeed(as_user("caelestia shell ipc gameMode disable"))
            wait_for_opacity("opacity_inactive", "0[.]8")
            effect("inactive", "normal")
            wait_for_opacity("opacity_inactive", "0[.]95")

            machine.succeed(f"{hyprctl('clients -j')} | ${pkgs.jq}/bin/jq '.[] | select(.class == \"vlc\") | .pid' | sort -u | xargs kill")
            machine.wait_until_succeeds(vlc(there=False), timeout=30)

        with subtest("a config repo's check is one of the health icon's"):
            machine.succeed("systemctl start system-health.service")
            machine.succeed(
                "${pkgs.jq}/bin/jq -e '.items[] | select(.name == \"Example\" and .level == \"ok\" and .text == \"All fine here\")' "
                "/run/system-health/status.json"
            )

        with subtest("a gvfs started outside the session can't mount on ~/.gvfs"):
            # A program run with a cleared environment gets a private D-Bus
            # and its own gvfs, without $XDG_RUNTIME_DIR, which mounts on
            # ~/.gvfs. Its mount, left dead when it went, made GTK's file
            # pickers fail on the home folder (desktop/thunar.nix). Started
            # here the same way, it has to find ~/.gvfs read-only and root's.
            home = machine.succeed("getent passwd ${user} | cut -d: -f6").strip()
            assert machine.succeed(f"stat -c %U:%a {home}/.gvfs").strip() == "root:555"
            machine.succeed(
                f"su ${user} -s /bin/sh -c 'env -i HOME={home} PATH=/run/current-system/sw/bin "
                "dbus-run-session -- sh -c \"${gvfs}/libexec/gvfsd & sleep 5; "
                f"findmnt {home}/.gvfs > /tmp/gvfs-mount; kill \\$!\"'"
            )
            mounted = machine.succeed("cat /tmp/gvfs-mount").strip()
            assert not mounted, f"the stray gvfs mounted on ~/.gvfs: {mounted}"
            # And the home folder lists, as a file picker would.
            machine.succeed(f"su ${user} -s /bin/sh -c 'ls -a {home} > /dev/null'")

        with subtest("an AppImage runs, marked as a program or not"):
            # NixOS can't start an AppImage as it is, so a double click
            # in Thunar did nothing (desktop/appimage.nix).
            #
            # Saved as a browser saves it, not marked as a program: a
            # double click opens it with its type's default app, as `gio
            # open` does here. That app has to be appimage-run, which
            # unpacks the AppImage under ~/.cache before it runs it.
            appimage = f"{home}/Sample.AppImage"
            machine.succeed(f"install -o ${user} -m 644 ${sampleAppImage} {appimage}")
            for mime in ["application/vnd.appimage", "application/x-iso9660-appimage"]:
                default = machine.succeed(as_user(f"${pkgs.xdg-utils}/bin/xdg-mime query default {mime}")).strip()
                assert default == "appimage-run.desktop", f"{mime} opens with {default}"
            machine.succeed(as_user(f"${pkgs.glib}/bin/gio open {appimage}"))
            machine.wait_until_succeeds(f"test -x {home}/.cache/appimage-run/*/AppRun", timeout=60)

            # Marked as a program: Thunar starts it as one, and the kernel
            # has to hand it to appimage-run (binfmt_misc).
            machine.succeed(f"chmod +x {appimage}")
            version = machine.succeed(as_user(f"{appimage} --version 2>&1"))
            assert "appimagetool" in version, f"the AppImage printed: {version}"

        with subtest("a hotkey set in the soundboard's window plays its sound"):
            # The window's Hotkeys page gives a sound a key chord, and
            # pressing it did nothing: PWSP reads the keyboards itself,
            # which takes a group the user isn't in. The chords are
            # Hyprland binds instead (desktop/soundpad.nix).
            #
            # Set as the page sets it, through the daemon, which saves
            # hotkeys.json.
            def bound(key: str, modmask: int, so: bool = True) -> str:
                test = f"any(.[]; .key == \"{key}\" and .modmask == {modmask} and .non_consuming)"
                return f"{hyprctl('binds -j')} | ${pkgs.jq}/bin/jq -e '{test if so else test + ' | not'}'"

            def state() -> str:
                return machine.succeed(as_user("pwsp-cli get state")).strip()

            machine.succeed(f"install -D -o ${user} -m 644 ${tone} {home}/Music/PWSP/tone.wav")
            machine.succeed(as_user(f"pwsp-cli set hotkey tone {home}/Music/PWSP/tone.wav"))
            machine.succeed(as_user("pwsp-cli set hotkey-key tone Alt+A"))
            # Alt is 8 among Hyprland's modifiers.
            machine.wait_until_succeeds(bound("A", 8), timeout=60)
            assert "Playing" not in state(), f"the soundboard plays before the key: {state()}"

            machine.send_key("alt-a")
            machine.wait_until_succeeds(as_user("pwsp-cli get state | grep -q Playing"), timeout=30)
            machine.succeed(as_user("pwsp-cli action stop"))

            # Another chord on the page: the old one goes, the new one
            # plays.
            machine.succeed(as_user("pwsp-cli set hotkey-key tone Ctrl+Shift+F9"))
            machine.wait_until_succeeds(bound("F9", 5), timeout=60)
            machine.succeed(bound("A", 8, so=False))
            machine.send_key("alt-a")
            machine.sleep(3)
            assert "Playing" not in state(), f"the chord that was taken off still plays: {state()}"
            machine.send_key("ctrl-shift-f9")
            machine.wait_until_succeeds(as_user("pwsp-cli get state | grep -q Playing"), timeout=30)
            machine.succeed(as_user("pwsp-cli action stop"))

            # And a reload of Hyprland's config, which drops every bind,
            # brings them back.
            machine.succeed(hyprctl("reload config-only"))
            machine.wait_until_succeeds(bound("F9", 5), timeout=60)
    except Exception:
        # Where it stopped, for the run's artifacts (check.yml).
        machine.screenshot("failure")
        raise
  '';
}
