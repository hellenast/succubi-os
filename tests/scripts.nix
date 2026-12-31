# The scripts' own tests: fresh-install.sh's functions, and `deploy`,
# `succubi-updates`, `succubi-pull`, `deploy-from-bar`, `steam-gamemode`,
# `succubi-settings`, `pwsp-hotkeys`, `succubi-first-wallpaper`, `succubi-pointer`, `succubi-effects`, `succubi-windows`, `succubi-display`, `succubi-sync`, `drive-sync` and `gh-git-credential` as the example machine's system has them, run against stand-ins for everything
# they would change (tests/scripts/*.bats; helpers.bash says how). And
# prepare-usb.sh writing to a folder, which changes nothing else, and
# prepare-usb.ps1 as far as PowerShell runs it outside Windows.
# Nothing is built, switched, pulled from GitHub or asked a password.
#
#   nix build .#checks.x86_64-linux.scripts -L
#
# With `coverage`, the same tests with bash tracing what it runs, and the
# result is the report of which lines of the scripts they reach
# (tests/coverage.sh):
#
#   nix build .#scripts-coverage -L
#
# With `mutation`, the mutation tests (tests/mutate.py): the scripts
# changed a little, one change at a time, to see whether a test notices.
# `sample` mutants picked with `seed` (0: all of them), or the ones
# `only` matches. tests/mutation.sh runs it.
{ pkgs, tools, coverage ? false, mutation ? null }:

pkgs.runCommand (if mutation != null then "scripts-mutation" else if coverage then "scripts-coverage" else "scripts-test")
  ({
    nativeBuildInputs = with pkgs; [
      bats
      git
      jq
      age
      rsync
      # prepare-usb.sh downloads with it (in the tests, from a folder).
      curl
      util-linux
      coreutils
      findutils
      diffutils
      gnugrep
      gnused
      # iconv, for the keys saved as UTF-16.
      glibc.bin
      # The build jobs' cache script compresses with it.
      zstd
      # prepare-usb.ps1 runs in it, up to what only Windows has.
      powershell
      # The filesystem it makes for NIXCFG, checked and read back.
      dosfstools
      mtools
    ] ++ pkgs.lib.optionals (coverage || mutation != null) [ python3 ];
    FRESH_INSTALL = ../fresh-install.sh;
    # Run as it is, with --folder: no stick and no root.
    PREPARE_USB = ../prepare-usb.sh;
    PREPARE_USB_PS1 = ../prepare-usb.ps1;
    GET_ISO_CMD = ../installer/get-iso.cmd;
    GITATTRIBUTES = ../.gitattributes;
    # The computer the install window's test shows the window
    # (tests/install-window.nix): the same fields as --describe prints.
    WINDOW_DESCRIBED = ./install-window/describe.json;
    # What check.yml's build jobs keep between runs with.
    NIX_BUILT_CACHE_SCRIPT = ../.github/scripts/nix-built-cache.sh;
    # What the module picker reads from the repo: the two module lists,
    # their descriptions, every machine's variables, and which modules
    # are the core's.
    REPO = pkgs.lib.fileset.toSource {
      root = ../.;
      fileset = pkgs.lib.fileset.unions [
        ../variables.nix
        ../hosts
        ../modules/default.nix
        ../modules/home/default.nix
        ../docs/modules.md
        ../installer/core-modules.nix
      ];
    };
    TOOL_DEPLOY = "${tools.deploy}/bin/deploy";
    TOOL_UPDATES = "${tools.succubiUpdates}/bin/succubi-updates";
    TOOL_PULL = "${tools.succubiPull}/bin/succubi-pull";
    TOOL_BAR = "${tools.deployFromBar}/bin/deploy-from-bar";
    TOOL_GAMEMODE = "${tools.steamGamemode}/bin/steam-gamemode";
    TOOL_SETTINGS = "${tools.succubiSettings}/bin/succubi-settings";
    TOOL_SOUNDPAD = "${tools.soundpadHotkeys}/bin/pwsp-hotkeys";
    TOOL_WALLPAPER = "${tools.firstWallpaper}/bin/succubi-first-wallpaper";
    TOOL_SYNC = "${tools.succubiSync}/bin/succubi-sync";
    TOOL_DRIVE_SYNC = "${tools.driveSync}/bin/drive-sync";
    TOOL_POINTER = "${tools.succubiPointer}/bin/succubi-pointer";
    TOOL_EFFECTS = "${tools.succubiEffects}/bin/succubi-effects";
    TOOL_WINDOWS = "${tools.succubiWindows}/bin/succubi-windows";
    TOOL_DISPLAY = "${tools.succubiDisplay}/bin/succubi-display";
    TOOL_GH_CREDENTIAL = "${tools.ghGitCredential}/bin/gh-git-credential";
  } // pkgs.lib.optionalAttrs (mutation != null) {
    MUTATION_SAMPLE = toString (mutation.sample or 0);
    MUTATION_SEED = toString (mutation.seed or 1);
    MUTATION_ONLY = mutation.only or "";
    # How many mutants at a time. Each runs bats, which runs the script
    # and its stand-ins: one per core is several times the machine.
    MUTATION_JOBS = toString (mutation.jobs or 2);
    # Which variable points the tests at which script.
    MUTATION_VARIABLES = "fresh-install.sh@FRESH_INSTALL deploy@TOOL_DEPLOY succubi-updates@TOOL_UPDATES succubi-pull@TOOL_PULL deploy-from-bar@TOOL_BAR steam-gamemode@TOOL_GAMEMODE succubi-settings@TOOL_SETTINGS pwsp-hotkeys@TOOL_SOUNDPAD succubi-first-wallpaper@TOOL_WALLPAPER succubi-sync@TOOL_SYNC drive-sync@TOOL_DRIVE_SYNC succubi-pointer@TOOL_POINTER succubi-effects@TOOL_EFFECTS succubi-windows@TOOL_WINDOWS succubi-display@TOOL_DISPLAY gh-git-credential@TOOL_GH_CREDENTIAL";
  })
  (if mutation != null then ''
    mkdir tools
    cp ${./coverage.py} tools/coverage.py
    cp ${./mutate.py} tools/mutate.py
    python3 tools/mutate.py ${./scripts} $out \
      fresh-install.sh=$FRESH_INSTALL deploy=$TOOL_DEPLOY succubi-updates=$TOOL_UPDATES \
      succubi-pull=$TOOL_PULL deploy-from-bar=$TOOL_BAR steam-gamemode=$TOOL_GAMEMODE \
      succubi-settings=$TOOL_SETTINGS pwsp-hotkeys=$TOOL_SOUNDPAD \
      succubi-first-wallpaper=$TOOL_WALLPAPER succubi-sync=$TOOL_SYNC \
      drive-sync=$TOOL_DRIVE_SYNC \
      succubi-pointer=$TOOL_POINTER \
      succubi-effects=$TOOL_EFFECTS \
      succubi-windows=$TOOL_WINDOWS \
      succubi-display=$TOOL_DISPLAY \
      gh-git-credential=$TOOL_GH_CREDENTIAL
  '' else if coverage then ''
    cp ${./coverage.sh} coverage.sh
    cp ${./coverage.py} coverage.py
    bash coverage.sh ${./scripts} $out
  '' else ''
    bats --print-output-on-failure ${./scripts}
    touch $out
  '')
