# Getting started

Installing SuccubiOS ([installing.md](installing.md)) leaves a machine with a small folder of its own, `~/.succubi-os`: its **config repo**. This page is about that folder: what's in it, how to change the machine through it, and what else it can hold.

## What's in it

| File | What it holds |
|---|---|
| `hosts/<name>/variables.nix` | The machine: laptop or desktop, graphics, disk, keyboard, monitors, and the modules it leaves out (`disabledModules`). [machines.md](machines.md) has every setting. |
| `hosts/<name>/user.json` | Who uses it: username, name, time zone, language, the SSH keys let in. |
| `hosts/<name>/hardware-configuration.nix` | What the installer detected. |
| `flake.nix` | Says the machines here are built with SuccubiOS. |
| `flake.lock` | The SuccubiOS commit this machine runs. |

The OS itself isn't there: `flake.nix` names this repo as an input, and `flake.lock` pins the commit. It's a git repository with one commit, made by the installer; what you change in the settings window is committed for you (`commitSettings`, [machines.md](machines.md)), and committing the rest is up to you.

## Changing the machine

Most changes need no file opened: the settings window's **This computer** page changes who uses the machine ([machines.md](machines.md#changing-who-uses-a-machine)) and whether it's set up as a low-end PC, its **Modules** page installs a module or leaves one out ([machines.md](machines.md#changing-the-modules-the-keyboard-and-the-low-end-setting)), and the bar's Deploy button updates it ([deploying.md](deploying.md)).

For the rest, edit `hosts/<name>/variables.nix` and run `deploy`:

- **A module on or off**: take its line out of `disabledModules`, or add one. [modules.md](modules.md) says what each module is, and which ones need an account or a device of yours first.
- **Monitors, keyboard**: `monitors`, `keyboardLayout` and the rest ([machines.md](machines.md#the-machines-variables)).

`deploy` builds what git knows about, so a new file needs a `git add` first. Then work through [manual-setup.md](manual-setup.md) for what a rebuild can't do on its own (accounts, pairing).

## More than one machine

One config repo can hold all of your machines, a folder each in `hosts/`. Install the next one from a stick that has the repo on it (`prepare-usb.sh` puts `~/.succubi-os` there by default) and pick "a new machine": the installer adds its folder, starting from a copy of one you already have ([installing.md](installing.md)). Push the repo somewhere private of your own (`git remote add origin <url>`, `git push -u origin main`) and each machine's Deploy pulls it before building.

What all of them share goes at the top of the repo instead of in each machine's folder:

- `user.json` — who uses the machines, for every machine without one of its own.
- `variables.nix` — any other setting, over SuccubiOS's defaults (cursor theme, first wallpaper, the browser's spaces, the languages text is read in: this repo's `variables.nix` lists them all).

## Modules, secrets and inputs of your own

- **Modules.** A `modules/default.nix` (and `modules/home/default.nix` for home-manager ones) with an `imports` list, laid out like this repo's, adds your own modules to SuccubiOS's on every machine in the repo. A machine leaves one out by name in `disabledModules`, the same way, and the installer's module picker offers them next to the OS's: the comment above a module's line is its description there, and `# needs: system/secrets.nix` after the line says what it can't be installed without. They get every variable as an argument, like the OS's modules, plus `configInputs` (your flake's inputs) and `configRoot` (the repo's folder). On a new machine they come with its first deploy, after the first login, not with the install itself ([installing.md](installing.md)): the stick only holds what the OS's own core needs.
- **Settings of the OS's modules.** Some of them take more than a variable, and are set from a module of yours:
  - `succubios.macropad.profiles` — what the macro pad's keys and knobs do ([macropad.md](macropad.md#changing-what-a-control-does)).
  - `succubios.browser.extensions` and `succubios.browser.ublockLists` — more extensions and filter lists for Zen and Helium, from a home module ([theming.md](theming.md#browser-extensions-homeappsbrowser-extensionsnix)).
  - `succubios.vscodium.extensions`, `.settings` and `.removedExtensions` — VSCodium's, from a home module ([theming.md](theming.md#vscodium-homeappsvscodiumnix)).
  - `succubios.sync.command` and `.source` — a program that brings files kept outside the repo (wallpapers on a cloud drive, say), and what to call where they come from. `deploy` runs it after every switch, and the bar counts what's waiting ([deploying.md](deploying.md#whats-not-deployed-yet)). Run with `--check`, it changes nothing and prints what it would do as JSON: `{"added": ["Wallpapers/a.jpg"], "changed": [], "removed": []}`.
  - `succubios.health.checks` — more checks for the bar's health icon, each a program that prints lines of `name<TAB>level<TAB>text`, the level being `ok`, `warn`, `error` or `off` ([snapshots.md](snapshots.md#more-checks-and-a-backup)). A backup of your own belongs there.
- **Secrets.** `secrets/secrets.yaml` and `.sops.yaml`, encrypted for an age key of yours ([secrets.md](secrets.md)). A new config has none, so `system/secrets.nix` and what needs it start out left out.
- **Inputs and outputs.** `flake.nix` is yours: add inputs next to `succubi-os`, and merge more outputs into what `lib.mkFlake` returns (a server's configuration, packages). An install keeps those inputs at the commits `flake.lock` names, and only fetches them with the first deploy, when the modules that use them arrive.

## Your own wallpapers

The wallpaper picker shows what's in `~/Pictures/Wallpapers`; a new install has SuccubiOS's own there and starts on it. Put yours in that folder, and name one in `defaultWallpaper` to have a machine start on it ([theming.md](theming.md#wallpapers)).

## Stable or unstable

A machine follows the stable version unless its config says otherwise: the bar and `deploy` bring what's on SuccubiOS's `main` branch, which only changes when a version is released. The unstable one is the `dev` branch, where each change goes first. **Update from**, on the settings window's Updates page, changes it, and so does `succubi-settings channel unstable` (or `stable`); then `deploy`. The choice is the config's, so it goes for every machine that shares it (on the same branch of it). What it changes is the input's address in `flake.nix`, with the commit `flake.lock` pins:

```nix
inputs.succubi-os.url = "github:hellenast/succubi-os";      # stable
inputs.succubi-os.url = "github:hellenast/succubi-os/dev";  # unstable
```

By hand, that's an edit of that line, `nix flake update succubi-os`, a commit of both files and `deploy`: how to go back from a stable version that doesn't have **Update from** yet (0.0.1). Going from unstable back to stable installs older versions of things, and a program may not open what its newer version saved: wait for the next stable version if you can. A machine installed from an unstable ISO starts on `dev`.

## Working on the OS itself

Changing SuccubiOS (a module, the installer) is done in a clone of this repo, anywhere you like, on its `dev` branch ([deploying.md](deploying.md#versions-and-branches)). To build your machine with that clone instead of the commit `flake.lock` pins, say where it is in your config repo's `variables.nix`:

```nix
{ osCheckout = "~/src/succubi-os"; }
```

`deploy` then builds the OS as it is in that folder, uncommitted changes to tracked files included, and the bar counts the commits made there. Its Deploy button pulls that clone instead of moving `flake.lock`. [deploying.md](deploying.md#checking-a-change-to-the-os) has the checks to run before pushing.
