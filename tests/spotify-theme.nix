# Spotify in the scheme's colours, and in the new ones when the scheme
# changes while it runs.
#
#   nix build .#checks.x86_64-linux.spotify-theme -L
#
# Runs the real Spotify, patched as on a machine
# (modules/home/apps/spotify.nix), on a screen nobody sees, and asks its
# window, through its developer tools, for the colours it shows. Nobody is
# logged in, so that's the page saying something went wrong, which has the
# whole app's styles. `home` is a machine's home-manager configuration.
{ pkgs, home }:

let
  inherit (pkgs) lib;
  installed = lib.findFirst (p: p ? withColours) (throw "no themed Spotify in home.packages") home.home.packages;
  # The same with its colours where the test can write them.
  spotify = installed.withColours "/tmp/spotify-theme.css";

  # The machine's template with every colour made up from `n`.
  colours = n: pkgs.runCommand "spotify-${toString n}.css" { } ''
    sed -E 's/\{\{ mode \}\}/dark/; s/\{\{ surfaceContainer\.hex \}\}/0000${toString n}/g
      s/\{\{ primary\.hex \}\}/00${toString n}00/g; s/\{\{ \w+\.hex \}\}/${toString n}0000/g
      s/\{\{ \w+\.(red|green|blue) \}\}/${toString n}/g' \
      ${pkgs.writeText "spotify.css" home.xdg.configFile."caelestia/templates/spotify.css".text} > $out
    ! grep '{{' $out
  '';

  check = pkgs.writers.writePython3 "spotify-theme-check" { libraries = [ pkgs.python3Packages.websockets ]; flakeIgnore = [ "E501" ]; } ''
    import asyncio
    import json
    import os
    import re
    import shutil
    import subprocess
    import sys
    import time
    import urllib.request

    import websockets

    before, after, app = sys.argv[1:]
    TARGET = "/tmp/spotify-theme.css"


    def window():
        for _ in range(30):
            if subprocess.run(["systemctl", "is-active", "-q", "spotify"]).returncode:
                sys.exit("Spotify quit")
            try:
                with urllib.request.urlopen("http://127.0.0.1:9333/json", timeout=2) as answer:
                    pages = [t for t in json.load(answer) if t["type"] == "page"]
                if pages:
                    return pages[0]["webSocketDebuggerUrl"]
            except OSError:
                pass
            time.sleep(1)
        sys.exit("Spotify opened no window")


    async def main():
        async with websockets.connect(window(), max_size=None) as socket:
            count = 0

            async def ask(method, **params):
                nonlocal count
                count += 1
                await socket.send(json.dumps({"id": count, "method": method, "params": params}))
                while True:
                    answer = json.loads(await asyncio.wait_for(socket.recv(), 20))
                    if answer.get("id") == count:
                        return answer["result"]

            async def shows(what, wanted, script):
                got = None
                for _ in range(30):
                    got = (await ask("Runtime.evaluate", expression=script, returnByValue=True))["result"].get("value")
                    if got == wanted:
                        print(f"{what}: {got}")
                        return
                    await asyncio.sleep(0.5)
                sys.exit(f"FAIL: {what}: {got}, not {wanted}")

            def style(of, name):
                return f"(e => e && getComputedStyle(e).getPropertyValue('{name}'))({of})"

            page = "document.querySelector('.encore-dark-theme')"
            button = "document.querySelector('#test-button')"
            await ask("Page.navigate", url="https://xpui.app.spotify.com/index.html")
            # With no scheme yet, Spotify's own.
            await shows("a panel with no scheme", "#121212", style(page, "--background-base"))
            # That page has no button in the accent colour, so one is added.
            await ask("Runtime.evaluate", expression="document.body.insertAdjacentHTML('beforeend', '<i id=test-button class=encore-bright-accent-set></i>')")
            for n, file in ((22, before), (77, after)):
                shutil.copyfile(file, TARGET + ".new")
                os.replace(TARGET + ".new", TARGET)
                await shows("a panel", f"#0000{n}", style(page, "--background-base"))
                await shows("the text", f"#{n}0000", style(page, "--text-base"))
                await shows("a button", f"rgb(0, {n // 10 * 17}, 0)", style(button, "background-color"))
                await shows("a button under the pointer", f"color-mix(in srgb, #00{n}00 88%, #{n}0000)", style(button, "--background-highlight"))
            # One that's half written changes nothing.
            with open(TARGET, "w") as f:
                f.write(":root { --spice-main: #ffffff; }")
            await asyncio.sleep(5)
            await shows("a panel, the file half written", "#000077", style(page, "--background-base"))


    # Every colour the app asks for is one it's given.
    used = set()
    for name in os.listdir(app):
        if name.endswith((".css", ".js")) and name not in ("colors.css", "caelestia.css"):
            with open(os.path.join(app, name), errors="replace") as f:
                used |= set(re.findall(r"var\((--spice-[a-z-]+)", f.read()))
    with open(before) as f:
        given = set(re.findall(r"(--spice-[a-z-]+):", f.read()))
    assert used and used <= given, f"colours the template doesn't have: {used - given}"
    asyncio.run(main())
  '';
in
assert lib.assertMsg (home.programs.caelestia.cli.settings.toggles.music.spotify.command == [ "spotify" ])
  "Super+M doesn't start Spotify";
pkgs.testers.runNixOSTest {
  name = "spotify-theme";
  nodes.machine = {
    virtualisation = { memorySize = 3072; cores = 4; };
    users.users.someone = { isNormalUser = true; uid = 1000; };
    fonts.packages = [ pkgs.dejavu_fonts ];
    systemd.services.spotify = {
      path = [ pkgs.dbus ];
      serviceConfig = { User = "someone"; RuntimeDirectory = "spotify"; RuntimeDirectoryMode = "0700"; };
      environment = {
        XDG_RUNTIME_DIR = "/run/spotify";
        WLR_BACKENDS = "headless";
        WLR_LIBINPUT_NO_DEVICES = "1";
        WLR_RENDERER = "pixman";
        NIXOS_OZONE_WL = "1";
        # What every login sets; without it Spotify looks for X11 and quits.
        XDG_SESSION_TYPE = "wayland";
      };
      # Without a session bus Spotify waits for one for good.
      script = ''
        exec dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
          ${lib.getExe pkgs.cage} -- ${spotify}/bin/spotify --disable-gpu \
          --remote-debugging-port=9333 --remote-allow-origins='*'
      '';
    };
  };
  testScript = ''
    machine.wait_for_unit("multi-user.target")
    machine.succeed("systemctl start spotify")
    try:
        print(machine.succeed("${check} ${colours 22} ${colours 77} ${spotify}/share/spotify/Apps/xpui 2>&1", timeout=80))
    except Exception:
        print(machine.execute("journalctl -u spotify -b --no-pager | tail -40")[1])
        raise
  '';
}
