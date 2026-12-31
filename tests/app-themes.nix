# The apps this repo themes get the scheme's colours, for every scheme the
# caelestia CLI in use can set, light and dark: each app's template (Steam,
# Heroic, Beeper, Helium, ZapZap, Spotify) with every colour filled in, Spotube
# patched, and git's diffs.
#
#   nix build .#checks.x86_64-linux.app-themes -L
#
# The CLI's 2.0 left colours out of its schemes that some of them used, and
# nothing said so: a placeholder it doesn't know stays in the file as it is,
# and Spotube started in its own colours. So the schemes and the files here
# are written by the CLI itself, not made up. `home` is a machine's
# home-manager configuration.
{ pkgs, home }:

let
  inherit (pkgs) lib;
  inherit (lib.findFirst (p: p ? spotubeThemeSync) (throw "no themed Spotube in home.packages") home.home.packages)
    spotube spotubeThemeSync spotubePalettes;
  deltaHook = lib.findFirst (lib.hasInfix "caelestia-delta-colours") (throw "no hook for delta's colours") home.caelestia.postHooks;

  # The machine's own ~/.config/caelestia, without the commands it runs
  # after a scheme change, and rendering into the test's folder.
  files = lib.filterAttrs (path: _: lib.hasPrefix "caelestia/templates/" path) home.xdg.configFile;
  settings = pkgs.writeText "config.json" (builtins.toJSON (lib.recursiveUpdate home.programs.caelestia.cli.settings { theme.postHook = ""; }));
  manifest = pkgs.writeText "templates.json" home.xdg.configFile."caelestia/themes/templates.json".text;

  check = pkgs.writers.writePython3 "app-themes-check" { flakeIgnore = [ "E501" ]; } ''
    import json
    import os
    import re
    import struct
    import subprocess
    import sys

    cli, sync, app, palettes_file, delta = sys.argv[1:]
    with open(palettes_file) as f:
        palettes = json.load(f)
    config = os.environ["XDG_CONFIG_HOME"]
    state = os.path.join(os.environ["XDG_STATE_HOME"], "caelestia")
    rendered = os.path.join(state, "theme")
    templates = sorted(os.listdir(os.path.join(config, "caelestia", "templates")))
    assert {"steam-material.css", "heroic.css", "beeper.css", "helium-theme.json", "zapzap.css", "spotify.css"} <= set(templates), templates


    def caelestia(*args):
        done = subprocess.run([cli, "scheme", *args], capture_output=True, text=True)
        return done.returncode, done.stdout, done.stderr


    def read(path):
        with open(path, errors="replace") as f:
            return f.read()


    def check_files(where):
        for name in templates:
            path = os.path.join(rendered, name)
            assert os.path.exists(path), f"{where}: {name} wasn't rendered"
            left = sorted(set(re.findall(r"{{.*?}}", read(path))))
            assert not left, f"{where}: {name} has colours the scheme doesn't: {left}"
            if name.endswith(".json"):
                json.loads(read(path))
        # What the CLI writes for apps by itself (GTK, Qt, Discord, btop...).
        for folder, _, names in os.walk(config):
            if not folder.startswith(os.path.join(config, "caelestia")):
                for name in names:
                    assert "{{" not in read(os.path.join(folder, name)), f"{where}: {folder}/{name} isn't filled in"
        # Chrome takes no theme whose version isn't numbers up to 65535.
        version = json.loads(read(os.path.join(rendered, "helium-theme.json")))["version"]
        assert re.fullmatch(r"(0|[1-9]\d{0,4})(\.(0|[1-9]\d{0,4})){3}", version), f"{where}: Helium's theme has version {version}"


    def check_spotube(where, colours, mode):
        done = subprocess.run([sync, app, palettes_file], capture_output=True, text=True)
        binary = done.stdout.strip()
        assert binary, f"{where}: no patched Spotube: {done.stderr}"
        want = {
            "accent": 0xFF << 24 | int(colours["primary"], 16),
            "text": 0xFF << 24 | int(colours["onSurface"], 16),
            "scrim": 0xCC000000 if mode == "dark" else 0x99000000,
        }
        with open(binary, "rb") as f:
            for palette, sets in palettes.items():
                for offset, roles in sets[mode]:
                    if roles[0] in want:
                        f.seek(offset)
                        got = struct.unpack("<Q", f.read(8))[0] >> 32
                        assert got == want[roles[0]], f"{where}: Spotube's {palette} {roles[0]} is {got:08x}"


    def check_delta(where, colours):
        out = os.path.join(state, "delta.gitconfig")
        subprocess.run([delta, out], check=True)
        assert "#" + colours["primary"] in read(out), f"{where}: git's diffs"


    problems = []
    tested = set()


    def check_scheme(name, flavour, mode):
        caelestia("set", "-m", mode)
        scheme = json.loads(read(os.path.join(state, "scheme.json")))
        if (scheme["name"], scheme["flavour"], scheme["mode"]) != (name, flavour, mode) or (name, flavour, mode) in tested:
            return  # a flavour without this mode
        where = f"{name} {flavour} {mode}"
        bad = len(problems)
        for test in (
            lambda: check_files(where),
            lambda: check_spotube(where, scheme["colours"], mode),
            lambda: check_delta(where, scheme["colours"]),
        ):
            try:
                test()
            except AssertionError as error:
                problems.append(str(error))
        tested.add((name, flavour, mode))
        print(f"{where}: {'ok' if len(problems) == bad else 'BAD'}")


    names = caelestia("list", "-n")[1].split()
    for name in names:
        code, _, err = caelestia("set", "-n", name)
        assert not code, f"{name}: not set: {err}"
        # The flavours of the scheme that's set.
        for flavour in caelestia("list", "-f")[1].split():
            code, _, err = caelestia("set", "-f", flavour)
            assert not code, f"{name} {flavour}: not set: {err}"
            for mode in ("dark", "light"):
                check_scheme(name, flavour, mode)

    print("\n".join(problems))
    assert not problems
    assert {mode for _, _, mode in tested} == {"dark", "light"}, f"only tested {tested}, of {names}"
  '';
in
pkgs.runCommand "app-themes-test" { } ''
  export HOME=$PWD/home LC_ALL=C.UTF-8
  export XDG_STATE_HOME=$HOME/state XDG_CONFIG_HOME=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_DATA_HOME=$HOME/data
  mkdir -p "$XDG_STATE_HOME/caelestia/theme" "$XDG_CONFIG_HOME"/caelestia/{templates,themes} "$XDG_CACHE_HOME" "$XDG_DATA_HOME"
  ${lib.concatStrings (lib.mapAttrsToList (path: file: ''
    cp ${pkgs.writeText (baseNameOf path) file.text} "$XDG_CONFIG_HOME/${path}"
  '') files)}
  cp ${settings} "$XDG_CONFIG_HOME/caelestia/config.json"
  sed "s|${home.xdg.stateHome}|$XDG_STATE_HOME|g" ${manifest} > "$XDG_CONFIG_HOME/caelestia/themes/templates.json"

  # The dynamic schemes are made from the wallpaper.
  ${pkgs.imagemagick}/bin/magick -size 640x360 gradient:'#3060c0-#e0a040' wallpaper.png
  ${lib.getExe' home.programs.caelestia.cli.package "caelestia"} wallpaper set "$PWD/wallpaper.png" 2>/dev/null
  ${check} ${lib.getExe' home.programs.caelestia.cli.package "caelestia"} \
    ${spotubeThemeSync} ${spotube}/share/spotube ${spotubePalettes} \
    ${lib.head (lib.splitString " " deltaHook)}
  touch $out
''
