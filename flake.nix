{
  description = "SuccubiOS: NixOS + Hyprland + caelestia-shell + mods";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Declarative Flatpak management, system-wide
    # (modules/desktop/flatpak.nix).
    nix-flatpak.url = "github:gmodena/nix-flatpak";

    # The desktop shell (bar, launcher, lock screen, dynamic theming...) and
    # the C++ CLI that drives it. Both are pinned to releases so `nix flake
    # update` leaves them where they are until we're ready to move on.
    caelestia-shell = {
      url = "github:caelestia-dots/shell/v2.7.0";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.quickshell.follows = "quickshell";
    };

    caelestia-cli = {
      url = "github:caelestia-dots/cli/v2.0.0";
      inputs.nixpkgs.follows = "nixpkgs";
      # The CLI's own copy of the shell, for the same reason.
      inputs.caelestia-shell.inputs.quickshell.follows = "quickshell";
    };

    # Quickshell, the toolkit caelestia-shell is built on, from its GitHub
    # mirror instead of the shell's default, its author's own git server
    # (git.outfoxxed.me): when that server is down, nothing here evaluates —
    # no deploy, no update. The mirror carries the same commits.
    quickshell = {
      url = "github:quickshell-mirror/quickshell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Not a flake, just the caelestia dotfiles repo (Hyprland config, fish,
    # Thunar/VSCodium/Zen config, ...). The modules use
    # pieces of it directly, some patched.
    caelestia-dots-src = {
      url = "github:caelestia-dots/caelestia";
      flake = false;
    };

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    helium-browser = {
      url = "github:oxcl/nix-flake-helium-browser";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Declares the Windows VM (modules/virtualisation/windows-vm.nix) in
    # libvirt, instead of setting it up in virt-manager by hand.
    nixvirt = {
      url = "github:AshleyYakeley/NixVirt";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Decrypts secrets/secrets.yaml at activation
    # (modules/system/secrets.nix), so secrets like the ProtonVPN WireGuard
    # config can live in this repo, encrypted.
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Declarative disk partitioning (modules/system/disko.nix): a
    # from-scratch install is one command from the live ISO instead of
    # cryptsetup/mkfs/mount by hand. Only partitions during a reinstall; on
    # normal rebuilds it just supplies the filesystem config.
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Runs the real Windows (GDK) build of Minecraft Bedrock Edition under
    # steam-run/Proton, with native Xbox sign-in
    # (modules/gaming/minecraft.nix). docs/gaming.md explains why this and
    # not mcpelauncher or Waydroid.
    bedrock-on-linux = {
      url = "github:Wyze3306/BedrockOnLinux";
      inputs.nixpkgs.follows = "nixpkgs";
    };


    # A weekly index of which nixpkgs package has which file, ready made:
    # what tells a command that isn't installed apart from a typo, and
    # what `, command` (comma) runs one from without installing it
    # (modules/home/terminal.nix). Building the index here instead would
    # take most of an hour and several GiB of RAM at every nixpkgs bump.
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Millennium, the Steam client modding framework the caelestia Steam
    # theme runs under (modules/gaming/steam.nix): nixpkgs' recipe for it,
    # that one file, at a fixed nixpkgs commit. Pinned in the URL, not just
    # in flake.lock, so `nix flake update` leaves it alone: it runs code
    # inside the Steam client, so a bump should mean reading the new
    # version first (docs/deploying.md). Not `pkgs.millennium` for the same
    # reason: that one moves with every nixpkgs bump.
    #
    # The commit is the one that has v3.8.0. Millennium has to keep up with
    # Steam, which updates itself: when the theme stops showing after a
    # Steam update, this is what needs bumping (docs/theming.md).
    millennium-package = {
      url = "https://raw.githubusercontent.com/NixOS/nixpkgs/31764266164a85c347367fba0e9feb6d6ac442c5/pkgs/by-name/mi/millennium/package.nix";
      flake = false;
    };
  };

  outputs = { nixpkgs, home-manager, ... } @ inputs: let
    system = "x86_64-linux";
    inherit (nixpkgs) lib;

    # The machines of a config repo: the folder at `root`, with one machine
    # per folder in its hosts/, and `configInputs`, that repo's own flake
    # inputs. A config repo is a flake of its own with this one as an
    # input (lib.mkFlake, below; templates/ has its skeleton). This repo's
    # own hosts/ are built the same way, with root = ./.: the example
    # machines, nobody's, which the install stick and the tests are made
    # from.
    #
    # What a config repo may hold, all of it optional but hosts/:
    #   hosts/<name>/     hardware-configuration.nix, variables.nix, user.json
    #   user.json         who uses the machines, when they share it
    #   variables.nix     settings its machines share, over this repo's defaults
    #   modules/          its own modules, listed in modules/default.nix and
    #                     modules/home/default.nix as this repo's are, and
    #                     left out by name in disabledModules the same way
    #   secrets/          its sops secrets (modules/system/secrets.nix)
    machinesOf = { root, configInputs }: let
      # Another repo's, not this one's: what's below under `own` is only
      # looked for there, so this repo's machines are built as ever.
      own = root != ./.;
      ownModules = root + "/modules";
      ownHome = ownModules + "/home";
      hasOwnModules = own && builtins.pathExists (ownModules + "/default.nix");
      hasOwnHome = own && builtins.pathExists (ownHome + "/default.nix");
      userKeys = { username = null; userDescription = null; timeZone = null; defaultLocale = null; sshAuthorizedKeys = null; };
      userOf = file: lib.optionalAttrs (builtins.pathExists file)
        (builtins.intersectAttrs userKeys (builtins.fromJSON (builtins.readFile file)));
    in rec {
      # One configuration per folder in hosts/, named after it. The folder
      # name is also the machine's hostname, so `nixos-rebuild switch --flake
      # .#` (no name after `#`) picks the right one by itself.
      hostnames = lib.optionals (builtins.pathExists (root + "/hosts"))
        (builtins.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir (root + "/hosts"))));

      # A machine's variables: this repo's variables.nix (the defaults:
      # cursor, first wallpaper, a stand-in for who uses the machine),
      # then what the config repo says for all its machines (its user.json
      # and variables.nix, if it has them), then the machine's own
      # hosts/<name>/user.json (who uses it: username, name, time zone,
      # language, SSH keys let in, and no other settings) and
      # hosts/<name>/variables.nix (hardware, keyboard, monitors, modules
      # left out). Passed to every module as plain arguments via
      # specialArgs — see docs/machines.md. fresh-install.sh's host_eval
      # merges them the same way.
      hostVars = hostname:
        import ./variables.nix
        // lib.optionalAttrs own (userOf (root + "/user.json")
          // lib.optionalAttrs (builtins.pathExists (root + "/variables.nix")) (import (root + "/variables.nix")))
        // userOf (root + "/hosts/${hostname}/user.json")
        // import (root + "/hosts/${hostname}/variables.nix")
        // { inherit hostname; };

      # Every module there is, as disabledModules names them
      # ("gaming/vr.nix", "home/apps/zen.nix"): the imports of
      # modules/default.nix and of modules/home/default.nix, here and in
      # the config repo. The second is a function, but its imports don't
      # use its arguments.
      namesIn = prefix: dir: map (file: prefix + lib.removePrefix "${toString dir}/" (toString file));
      homeImports = dir: let home = import dir; in
        (if builtins.isFunction home then home (builtins.mapAttrs (_: _: null) (builtins.functionArgs home)) else home).imports;
      # The config repo's own, of those.
      ownModuleNames =
        lib.optionals hasOwnModules (namesIn "" ownModules (import ownModules).imports)
        ++ lib.optionals hasOwnHome (namesIn "home/" ownHome (homeImports ownHome));
      moduleNames =
        # Once each: a config repo's module named like one here goes on
        # and off with it.
        lib.unique (
          namesIn "" ./modules (import ./modules/default.nix).imports
          ++ namesIn "home/" ./modules/home (homeImports ./modules/home)
          ++ ownModuleNames
        );

      # The modules a fresh install starts with (installer/core-modules.nix),
      # and, for a machine, the ones it has that aren't among them: those
      # come with the first deploy, after the first login
      # (installer/first-boot.nix).
      #
      # A config repo's own modules are never among the first: what one
      # needs (a package of its own, another flake, a download) is nothing
      # the live stick holds, whatever the module is called. One named
      # like a core module comes with the first deploy too, on top of the
      # OS's, which the install has put there.
      nonCoreModules = builtins.filter (module: !(builtins.elem module coreModules)) moduleNames;
      deferredModules = vars: builtins.filter (module: !(builtins.elem module vars.disabledModules))
        (lib.unique (nonCoreModules ++ ownModuleNames));

      # What a machine is made of: the arguments every module gets
      # (specialArgs) and the list of modules, from its variables (`vars`)
      # and its hardware-configuration.nix (`hardware`). `leftOut` is more
      # modules to leave out, on top of the machine's own disabledModules;
      # `withOwn = false` leaves out every one of the config repo's own.
      machineParts = { vars, hardware, leftOut ? [ ], extraModules ? [ ], withOwn ? true }: let
        # `inputs` is this repo's, whichever repo the machine is in: what
        # the modules here are written against. A config repo's own
        # modules find its inputs in `configInputs`, and its folder in
        # `configRoot` (where the modules here look for what belongs to
        # the machines: secrets/, hosts/).
        # The modules left out are handed over under another name
        # (disabledModules is NixOS's own word, for something else): what
        # this system is built without, for the command that compares it
        # with what's saved (system/settings.nix).
        args = { inherit inputs configInputs; configRoot = root; modulesLeftOut = vars.disabledModules ++ leftOut; }
          // removeAttrs vars [ "disabledModules" ];

        # The modules left out, as paths: the files under modules/, the
        # home/ ones from home-manager's module list. A name is looked for
        # here and in the config repo's modules/.
        disabled = home: lib.concatMap (module: [ (./modules + "/${module}") ] ++ lib.optional own (ownModules + "/${module}"))
          (builtins.filter (module: lib.hasPrefix "home/" module == home) (vars.disabledModules ++ leftOut));

        # The config repo's module list (modules/default.nix, or
        # modules/home/default.nix with "home/" for `prefix`) without the
        # modules left out. Those aren't in disabledModules alone, as the
        # ones here are: a module there is still read before it's dropped,
        # its `imports` included, and one of the config repo's may import
        # from an input of that repo's own. Such an input is nothing the
        # live stick holds, and an install from it has no network to get
        # it with: the core has to evaluate without it.
        ownList = prefix: dir: let
          list = import dir;
          kept = module: module // {
            imports = builtins.filter
              (file: !(builtins.elem (prefix + lib.removePrefix "${toString dir}/" (toString file)) (vars.disabledModules ++ leftOut)))
              (module.imports or [ ]);
          };
        in lib.setDefaultModuleLocation "${toString dir}/default.nix"
          (if builtins.isFunction list
           then lib.setFunctionArgs (moduleArgs: kept (list moduleArgs)) (builtins.functionArgs list)
           else kept list);
      in {
        specialArgs = args;
        modules = [
          # All system modules (see modules/default.nix), minus the ones this
          # machine leaves out. Modules that need another flake's NixOS
          # module (sops-nix, disko, NixVirt, nix-flatpak) import it
          # themselves.
          ./modules
        ] ++ lib.optional (hasOwnModules && withOwn) (ownList "" ownModules) ++ [
          { disabledModules = disabled false; }
          # The commit the system is built from ("<commit>-dirty" with
          # uncommitted changes; `nixos-version --configuration-revision`
          # shows it): the config repo's. The bar's count of commits not
          # deployed yet starts from it (modules/system/nix.nix). Built
          # from git, as `deploy` does; null from a plain
          # folder.
          { system.configurationRevision = configInputs.self.rev or configInputs.self.dirtyRev or null; }
          hardware
        ] ++ lib.optional own {
          # A config repo's machine: the commit of this repo it's built
          # with too, which is where the bar's count of the OS's own
          # commits not deployed yet starts from.
          environment.etc."succubios/os-rev".text = inputs.self.rev or inputs.self.dirtyRev or "";
        } ++ [

          # The user's home-manager config (modules/home), minus the ones this
          # machine leaves out. Two separate definitions, so modules/home stays
          # a top-level module of the user's config rather than an import of
          # one: that keeps the order its packages are merged in.
          home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.backupFileExtension = "hm-backup";
            home-manager.extraSpecialArgs = args;
            home-manager.users.${vars.username} = import ./modules/home;
          }
          { home-manager.users.${vars.username}.disabledModules = disabled true; }
          # What a home module needs written outside the home folder:
          # Helium's policy file, in /etc.
          ./modules/home/apps/helium-policy.nix
        ] ++ lib.optional (hasOwnHome && withOwn) { home-manager.users.${vars.username}.imports = [ (ownList "home/" ownHome) ]; }
        ++ extraModules;
      };

      # A machine in hosts/: what mkHost below builds it from.
      hostParts = hostname: machineParts {
        vars = hostVars hostname;
        hardware = root + "/hosts/${hostname}/hardware-configuration.nix";
      };

      # The same machine with only the core modules, as a fresh install
      # leaves it: what's missing is listed for it, and its first login
      # starts the deploy that brings it (installer/first-boot.nix). A
      # machine with nothing outside the core is simply itself.
      #
      # `deferred` names what the first deploy brings; of those, only the
      # ones outside the core are left out of the OS's modules here (a
      # config repo's own zen.nix is still to come, the OS's is installed).
      coreParts = { vars, hardware }: let
        deferred = deferredModules vars;
      in machineParts {
        inherit vars hardware;
        leftOut = builtins.filter (module: !(builtins.elem module coreModules)) deferred;
        withOwn = false;
        extraModules = [ ./installer/core-hardware.nix ] ++ lib.optional (deferred != [ ]) {
          imports = [ ./installer/first-boot.nix ];
          succubios.deferredModules = deferred;
        };
      };
      coreConfig = parts: lib.nixosSystem ({ inherit system; } // coreParts parts);
      coreSystem = parts: (coreConfig parts).config.system.build.toplevel;

      mkHost = hostname: lib.nixosSystem ({ inherit system; } // hostParts hostname);

      # What a config repo's flake gives out: a system per machine, and
      # each one's core, by name: what fresh-install.sh builds and puts on
      # the disk (`nix build .#coreSystems.<name>`).
      nixosConfigurations = lib.genAttrs hostnames mkHost;
      coreSystems = lib.genAttrs hostnames (hostname: coreSystem {
        vars = hostVars hostname;
        hardware = root + "/hosts/${hostname}/hardware-configuration.nix";
      });
      # And the script that partitions, encrypts and mounts each one's
      # disk for that install (disko's, modules/system/disko.nix), as its
      # core makes it. The whole machine's would be the same script, but
      # asking for it reads every module the machine has, and so needs
      # every input they import from: a config repo's own aren't on the
      # live stick, and an install from it has no network.
      coreDiskSetup = lib.genAttrs hostnames (hostname: (coreConfig {
        vars = hostVars hostname;
        hardware = root + "/hosts/${hostname}/hardware-configuration.nix";
      }).config.system.build.destroyFormatMount);
    };

    coreModules = import ./installer/core-modules.nix;

    # This repo's own machines: the examples in hosts/.
    machines = machinesOf { root = ./.; configInputs = inputs; };
    inherit (machines) hostnames hostVars machineParts nonCoreModules coreSystem;

    # The example desktop with every module there is, none left out: what
    # GitHub builds whole, so a module the examples leave out still gets
    # built, and what the boot test boots in a VM (tests/desktop-boot.nix),
    # these very modules with only its own overrides on top. Its secrets
    # are the made-up ones in tests/secrets: a real machine's are in its
    # config repo, and this repo has none.
    everythingWith = more: machineParts {
      vars = hostVars "example" // { disabledModules = [ ]; } // more;
      hardware = ./hosts/example/hardware-configuration.nix;
      extraModules = [ { sops.defaultSopsFile = lib.mkForce ./tests/secrets/secrets.yaml; } ];
    };
    everything = everythingWith { };

    # The scripts with tests (tests/scripts.nix), as the example machine's
    # system has them: the deploy commands (system/nix.nix) and the watcher
    # that turns GameMode on for Steam's games (gaming/steam.nix).
    scriptTools = let
      build = inputs.self.nixosConfigurations.example.config.system.build;
    in build.deployTools // { inherit (build) steamGamemode succubiSettings; }
      # The soundboard is a module the example leaves out.
      // { inherit (inputs.self.nixosConfigurations.example-everything.config.system.build) soundpadHotkeys; }
      # git's GitHub helper, from the development tools (apps/dev.nix),
      # which the example leaves out too.
      // { inherit (inputs.self.nixosConfigurations.example-everything.config.system.build) ghGitCredential; }
      # A machine whose config repo syncs files (succubios.sync), which no
      # example does: `succubi-sync` around a program the tests stand in
      # for. And the first login's wallpaper pick, which every machine
      # has the same (home/first-wallpaper.nix).
      // {
        succubiSync = build.syncAs "the-config-repos-sync";
        firstWallpaper = import ./modules/home/first-wallpaper.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          own = "succubios.png";
        };
        # What brings the wallpapers from Proton Drive
        # (system/drive-sync.nix), with one folder to bring.
        driveSync = import ./modules/system/drive-sync.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          folders = [ { name = "Wallpapers"; remote = "/my-files/Wallpapers"; local = "$HOME/Pictures/Wallpapers"; } ];
        };
        # And the pointer's acceleration, the same on every machine too
        # (home/pointer.nix).
        succubiPointer = import ./modules/home/pointer.nix { pkgs = nixpkgs.legacyPackages.${system}; };
        # And the windows' effects (home/effects.nix).
        succubiEffects = import ./modules/home/effects.nix { pkgs = nixpkgs.legacyPackages.${system}; };
        # And the screens' settings (home/display).
        succubiDisplay = import ./modules/home/display { pkgs = nixpkgs.legacyPackages.${system}; };
        # And tiles or windows that lie over each other (home/windows).
        succubiWindows = (import ./modules/home/windows { pkgs = nixpkgs.legacyPackages.${system}; }).command;
      };

    # The install stick's two ISOs (installer/): what both are built from.
    installer = import ./installer {
      inherit inputs lib system hostnames hostVars machineParts nonCoreModules coreSystem;
    };
  in {
    # For a config repo's flake.nix (templates/config has one), whose
    # whole `outputs` can be this:
    #
    #   outputs = inputs: inputs.succubi-os.lib.mkFlake { inherit inputs; root = ./.; };
    #
    # Its machines (nixosConfigurations) and their cores
    # (legacyPackages.x86_64-linux.coreSystems), from its hosts/. A repo
    # with more to give out (a server, packages) merges it in with `//`.
    # machinesOf is the rest of what's known about them, for the same use.
    lib = {
      inherit machinesOf;
      # The flake.lock of a config repo with this flake as its one input,
      # pinned to the state this flake is in (installer/config-lock.nix).
      configLock = import ./installer/config-lock.nix {
        lock = builtins.fromJSON (builtins.readFile ./flake.lock);
        inherit (inputs) self;
      };
      mkFlake = { inputs, root }: let
        its = machinesOf { inherit root; configInputs = inputs; };
      in {
        inherit (its) nixosConfigurations;
        legacyPackages.${system} = { inherit (its) coreSystems coreDiskSetup; };
      };
    };

    # The skeleton of a config repo (`nix flake init -t github:hellenast/succubi-os`
    # in an empty folder); fresh-install.sh starts a new machine's from it.
    templates.default = {
      path = ./templates/config;
      description = "A config repo: your machines, built with SuccubiOS";
    };

    nixosConfigurations = machines.nixosConfigurations // {
      example-everything = lib.nixosSystem ({ inherit system; } // everything);
    };
    # Under legacyPackages, which may hold more than packages.
    legacyPackages.${system} = {
      # A machine's core system, by name: what fresh-install.sh builds and
      # puts on the disk (`nix build .#coreSystems.<name>`), and the
      # script that sets up its disk first.
      inherit (machines) coreSystems coreDiskSetup;

      # The two ISOs' systems themselves, for what's built from one
      # besides the ISO: the install window alone, to try on a desktop
      # (`nix build .#installerSystems.live.config.system.build.installWindow`),
      # and the tests that boot the live session.
      installerSystems = { inherit (installer) live minimal; };

      # The install stick's ISO: this config's own desktop as a live
      # session, to look around in before installing anything, with a
      # window that installs it (installer/live.nix). It holds every
      # machine's core system, so the install needs no internet.
      # prepare-usb.sh builds it with `nix build .#installer-iso` and
      # writes it to the stick.
      #
      # Here and not under packages, which `nix build` looks in first and
      # then here, so the command is the same. What it holds is worked
      # out by building something small while it's evaluated
      # (installer/default.nix's list of build inputs), and
      # `nix flake check --no-build`, which goes through every package,
      # builds nothing: with the ISO among them it failed on any machine
      # that hadn't built that list already, GitHub's included.
      installer-iso = installer.live.config.system.build.isoImage;
    };

    packages.${system} = {
      # The small one, text only: NixOS's minimal installer plus a
      # `fresh-install` command (installer/iso.nix). For a machine with
      # too little RAM to run a desktop from RAM, and it downloads
      # everything it installs (`prepare-usb.sh --minimal`).
      installer-iso-minimal = installer.minimal.config.system.build.isoImage;

      # disko's CLI, for fresh-install.sh. Built from here, it uses this
      # flake's nixpkgs (the `follows` in the inputs): the one the machines
      # and the installer ISO are built from, so on that ISO everything it
      # needs is already there. `nix run --inputs-from . disko` would build
      # it from disko's own nixpkgs instead — hundreds of MiB more to
      # download, and a compiler, which a live ISO's RAM can't hold.
      #
      # Its package.nix reads `stdenv.isDarwin`, deprecated in nixpkgs (an
      # evaluation warning every time; upstream still has it). The override
      # hands it the current attribute's answer under the old name — it's
      # only used for that, so the package itself doesn't change.
      disko = inputs.disko.packages.${system}.disko.override {
        stdenv = nixpkgs.legacyPackages.${system}.stdenv // {
          isDarwin = nixpkgs.legacyPackages.${system}.stdenv.hostPlatform.isDarwin;
        };
      };

      # The installer, with the OS it installs: this flake as it is, and
      # the flake.lock a config repo has with it as its one input
      # (installer/config-lock.nix), so the machine is built with this
      # very commit and nothing is asked of GitHub. The install stick's
      # ISOs have it as their `fresh-install` command
      # (installer/common.nix); on any other NixOS installer that's online:
      #   sudo nix --extra-experimental-features 'nix-command flakes' run github:hellenast/succubi-os#fresh-install
      fresh-install = let
        pkgs = nixpkgs.legacyPackages.${system};
        configLock = pkgs.runCommand "config.lock" {
          nativeBuildInputs = [ pkgs.jq ];
          lock = inputs.self.lib.configLock;
          passAsFile = [ "lock" ];
        } "jq . \"$lockPath\" > $out";
      in pkgs.writeShellApplication {
        name = "fresh-install";
        # What the script may not find on an installer that isn't SuccubiOS's:
        # git (the new machine's config is a git repo from the start), jq
        # (--describe and --answers, which the install window uses) and
        # age-keygen (to check an age key without downloading it).
        runtimeInputs = with pkgs; [ util-linux findutils coreutils git jq age ];
        text = ''
          if ((EUID != 0)); then exec sudo "$0" "$@"; fi
          STICK_REPO=${inputs.self.outPath} STICK_LOCK=${configLock} exec bash ${./fresh-install.sh} "$@"
        '';
      };

      # Makes the install stick (prepare-usb.sh), from a machine that has
      # Nix and no copy of the OS:
      #   sudo nix run github:hellenast/succubi-os#prepare-usb -- [OPTIONS] [DEVICE]
      prepare-usb = nixpkgs.legacyPackages.${system}.writeShellApplication {
        name = "prepare-usb";
        runtimeInputs = with nixpkgs.legacyPackages.${system}; [
          util-linux dosfstools rsync curl coreutils diffutils findutils gawk gnused gnugrep xorriso
        ];
        text = ''exec bash ${inputs.self.outPath}/prepare-usb.sh "$@"'';
      };

      # Builds the system of a machine being installed, on this one, and
      # sends it over: for a machine with too little RAM to build its own
      # (installer/build-for.sh; fresh-install.sh says when to run it).
      #   nix run github:hellenast/succubi-os#build-for -- ADDRESS
      build-for = nixpkgs.legacyPackages.${system}.writeShellApplication {
        name = "build-for";
        runtimeInputs = with nixpkgs.legacyPackages.${system}; [ openssh coreutils gnutar gnused gnugrep ];
        text = builtins.readFile ./installer/build-for.sh;
      };

      # The scripts' tests (checks.scripts, below) again, with bash tracing
      # what it runs: the result is the report of which of the scripts'
      # lines the tests reach (tests/coverage.sh, docs/deploying.md).
      scripts-coverage = import ./tests/scripts.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        tools = scriptTools;
        coverage = true;
      };

      # The mutation tests of the same scripts: each changed a little, one
      # change at a time, to see whether a test notices (tests/mutate.py).
      # All the mutants here, which takes a while; tests/mutation.sh runs
      # a sample, or the ones on some lines (docs/deploying.md).
      scripts-mutation = lib.makeOverridable (mutation: import ./tests/scripts.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        tools = scriptTools;
        inherit mutation;
      }) { sample = 0; seed = 1; only = ""; jobs = 2; };
    };

    # Tests, run on GitHub for every push, pull request and flake input
    # bump (.github/workflows/check.yml), or here with
    # `nix build .#checks.x86_64-linux.<name> -L` (docs/deploying.md).
    checks.${system} = {
      # The example desktop with every module, booted in a VM, all the
      # way to the caelestia shell on screen, with no failed units
      # (tests/desktop-boot.nix).
      desktop-boot = import ./tests/desktop-boot.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        # As a machine whose config repo names a wallpaper of its own to
        # start on, which isn't there at the first login: it comes
        # later, with whatever that repo brings its wallpapers with.
        host = everythingWith { defaultWallpaper = "theirs.jpg"; };
      };

      # The lock screen's notifications each on a line of their own, with
      # game mode on and off (tests/lock-notifications.nix).
      lock-notifications = import ./tests/lock-notifications.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # Whole conversations with the voice assistant, with stand-ins for
      # the microphone, the speakers and who answers
      # (tests/voice-assistant.nix).
      voice-assistant = import ./tests/voice-assistant.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        build = inputs.self.nixosConfigurations.example-everything.config.system.build.voiceAssistant;
      };

      # The dashboard's AI tab: its buttons, the words as they're said,
      # the limits and the history (tests/voice-tab.nix).
      voice-tab = import ./tests/voice-tab.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # Game mode stops every animation of the shell's, and gives them
      # back (tests/game-mode-animations.nix).
      game-mode-animations = import ./tests/game-mode-animations.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # What the shell and Hyprland cost to draw with game mode off and on,
      # and with its corners round (tests/game-mode-performance.nix).
      game-mode-performance = import ./tests/game-mode-performance.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        host = machineParts {
          vars = hostVars "example";
          hardware = ./hosts/example/hardware-configuration.nix;
          leftOut = nonCoreModules;
        };
      };

      # Icons shown in the shell's colours don't crash it
      # (tests/icon-colours.nix).
      icon-colours = import ./tests/icon-colours.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # A tray icon's menu while its entries, and then the icon, go away:
      # none of the menu's lines fails (tests/tray-menu.nix).
      tray-menu = import ./tests/tray-menu.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # The settings window's "This computer" and "Modules" pages: the
      # low-end switch and the deploy it asks for, a switch for every
      # module (tests/settings-pages.nix).
      settings-pages = import ./tests/settings-pages.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # A drive that doesn't answer doesn't hold up the installer
      # (tests/fresh-install-stuck-drive.nix).
      fresh-install-stuck-drive = import ./tests/fresh-install-stuck-drive.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        freshInstall = inputs.self.packages.${system}.fresh-install;
      };

      # The switch for no doubles of what Beeper notifies
      # (tests/beeper-notifications.nix).
      beeper-notifications = import ./tests/beeper-notifications.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # The Fun page's extras, off in game mode and closed on a low-end PC
      # (tests/game-mode-extras.nix).
      game-mode-extras = import ./tests/game-mode-extras.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
        lowEndShell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-laptop-intel.config.home-manager.users)).programs.caelestia.package;
        lowEndHyprland = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-laptop-intel.config.home-manager.users)).xdg.configFile."caelestia/hypr-user.lua".text;
      };

      # Windows that lie over each other: the title bars, minimise and
      # Alt+Tab, with the real Hyprland (tests/windows-style.nix).
      windows-style = import ./tests/windows-style.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        host = machineParts {
          vars = hostVars "example";
          hardware = ./hosts/example/hardware-configuration.nix;
          leftOut = nonCoreModules;
        };
      };

      # An app going fullscreen on a screen that can do HDR, in a VM: the
      # screen stays as it was (tests/fullscreen-hdr.nix).
      fullscreen-hdr = import ./tests/fullscreen-hdr.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        host = machineParts {
          vars = hostVars "example";
          hardware = ./hosts/example/hardware-configuration.nix;
          leftOut = nonCoreModules;
        };
      };

      # The settings window's Fun page: every switch and drop-down, and
      # what each saves (tests/fun-page.nix).
      fun-page = import ./tests/fun-page.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # The settings window's Display page: what it offers, how the screens
      # are put next to each other, and trying, keeping and going back
      # (tests/display-page.nix).
      display-page = import ./tests/display-page.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # The same settings with the real Hyprland and two screens, in a VM
      # (tests/display-settings.nix).
      display-settings = import ./tests/display-settings.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        host = machineParts {
          vars = hostVars "example";
          hardware = ./hosts/example/hardware-configuration.nix;
          leftOut = nonCoreModules;
        };
      };

      # The launcher's list while keys are typed at random: every line
      # the result for its place, with animations moving, held still by
      # game mode, and off in the settings (tests/launcher-list.nix).
      launcher-list = import ./tests/launcher-list.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # Two-finger scrolling in the shell's lists: how far, the glide
      # after it, the ends, and a mouse wheel left alone
      # (tests/touchpad-scroll.nix).
      touchpad-scroll = import ./tests/touchpad-scroll.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # The utilities panel: its toggle for the mouse's acceleration,
      # next to game mode's and on a low-end machine, which has none,
      # and a recording's play button (tests/utilities-panel.nix).
      utilities-panel = import ./tests/utilities-panel.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
        lowEndShell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-laptop-intel.config.home-manager.users)).programs.caelestia.package;
      };

      # The window that asks for a Wi-Fi password, with a network that
      # takes its time to connect (tests/wifi-password.nix).
      wifi-password = import ./tests/wifi-password.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        shell = (builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users)).programs.caelestia.package;
      };

      # The install window's switch for a low-end machine: what it starts
      # as, what a click does, and what the install is then asked for
      # (tests/install-window.nix).
      install-window = import ./tests/install-window.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        window = installer.live.config.system.build.installWindow;
      };

      # A new machine's first deploy, started by the step that finishes
      # an install, gets to its end though it removes that step
      # (tests/first-boot.nix).
      first-boot = import ./tests/first-boot.nix { pkgs = nixpkgs.legacyPackages.${system}; };

      # The module that keeps a laptop's ports for the home Wi-Fi, on
      # machines with and without the secrets it reads
      # (tests/home-network.nix).
      home-network = import ./tests/home-network.nix { pkgs = nixpkgs.legacyPackages.${system}; inherit inputs; };

      # The backup, on machines with and without the bar's health icon
      # (tests/backup.nix).
      backup = import ./tests/backup.nix { pkgs = nixpkgs.legacyPackages.${system}; };

      # Games in a subvolume of their own, out of the snapshots of /home,
      # and the saves still in them (tests/separate-games.nix).
      separate-games = import ./tests/separate-games.nix { pkgs = nixpkgs.legacyPackages.${system}; };

      # ~/.cache and the Proton builds too, moved at boot before the login
      # (tests/separate-caches.nix).
      separate-caches = import ./tests/separate-caches.nix { pkgs = nixpkgs.legacyPackages.${system}; };

      # The links Millennium is loaded through, made in a stand-in for
      # Steam's folder (tests/millennium-links.nix).
      millennium-links = import ./tests/millennium-links.nix { pkgs = nixpkgs.legacyPackages.${system}; };

      # What's written into Zen's profile for the spaces a config repo
      # lists, and that nothing is with none (tests/zen-spaces.nix).
      zen-spaces = import ./tests/zen-spaces.nix { pkgs = nixpkgs.legacyPackages.${system}; };

      # Beeper's stylesheet: a real file in its folder, copied there on
      # every scheme change and deploy (tests/beeper-css.nix).
      beeper-css = import ./tests/beeper-css.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        home = builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users);
      };

      # Vesktop's window buttons, in a browser: icons, as on every other
      # window, not Midnight's coloured dots (tests/vesktop-buttons.nix).
      vesktop-buttons = import ./tests/vesktop-buttons.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        home = builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users);
      };

      # The apps in the scheme's colours, with every scheme the caelestia
      # CLI has (tests/app-themes.nix).
      app-themes = import ./tests/app-themes.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        home = builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users);
      };

      # Spotify in the scheme's colours, and in the new ones when the
      # scheme changes while it runs (tests/spotify-theme.nix).
      spotify-theme = import ./tests/spotify-theme.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        home = builtins.head (builtins.attrValues inputs.self.nixosConfigurations.example-everything.config.home-manager.users);
      };

      # The installer's functions and the deploy scripts, each against
      # stand-ins for what it would change (tests/scripts.nix).
      scripts = import ./tests/scripts.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        tools = scriptTools;
      };

      # The development tools on a machine that leaves the user's secrets
      # out: git's GitHub helper took the path of the secrets' env file
      # from a module that isn't there, and the machine didn't evaluate.
      # Evaluating this is the test.
      dev-without-secrets = let
        without = everythingWith { disabledModules = [ "home/secrets.nix" ]; };
        machine = lib.nixosSystem { inherit (without) specialArgs modules; };
        home = builtins.head (builtins.attrValues machine.config.home-manager.users);
        helper = lib.last home.programs.git.settings.credential."https://github.com".helper;
      in assert lib.assertMsg (lib.hasInfix "/bin/gh-git-credential " helper && lib.hasInfix "/dev/null" helper)
          "git's helper for GitHub, without the user's secrets, is: ${helper}";
        nixpkgs.legacyPackages.${system}.runCommand "dev-without-secrets" { } "touch $out";

      # LACT is on a machine with an AMD card, with the amdgpu driver's
      # overclocking unlocked and nothing else changed from the kernel's
      # defaults, and on no other machine (modules/gaming/lact.nix).
      # Evaluating this is the test.
      lact-amd-only = let
        has = gpus: let
          inherit (lib.nixosSystem { inherit (everythingWith { inherit gpus; }) specialArgs modules; }) config;
        in {
          lact = config.services.lact.enable;
          masks = builtins.filter (lib.hasPrefix "amdgpu.ppfeaturemask=") config.boot.kernelParams;
        };
        expect = gpus: wanted: lib.assertMsg (has gpus == wanted) "with ${toString gpus}: ${builtins.toJSON (has gpus)}";
        none = { lact = false; masks = [ ]; };
      in assert expect [ "amd" ] { lact = true; masks = [ "amdgpu.ppfeaturemask=0xfff7ffff" ]; };
        assert expect [ "intel" ] none;
        assert expect [ "nvidia" ] none;
        nixpkgs.legacyPackages.${system}.runCommand "lact-amd-only" { } "touch $out";

      # Sober may reach Discord's socket, both where the Flatpak and any
      # other Discord app have it, and still PipeWire's: without the first
      # two, switching on its Discord option stops it at a "Permission
      # Update Required" window (modules/gaming/roblox.nix). Evaluating
      # this is the test.
      sober-permissions = let
        granted = inputs.self.nixosConfigurations.example-everything.config.services.flatpak.overrides.settings."org.vinegarhq.Sober".Context.filesystems;
        missing = lib.subtractLists granted [ "xdg-run/app/com.discordapp.Discord:create" "xdg-run/discord-ipc-0" "xdg-run/pipewire-0" ];
      in assert lib.assertMsg (missing == [ ]) "Sober isn't given: ${toString missing}";
        nixpkgs.legacyPackages.${system}.runCommand "sober-permissions" { } "touch $out";

      # The version and the branch a new machine follows go together: a
      # stable version (0.0.2) follows the repo's own branch, main, and an
      # unstable one (0.0.2-unstable) dev. Releasing a version changes
      # both (docs/deploying.md), and a machine installed from an ISO with
      # one of them left behind would go to the other branch's OS at its
      # first update. Evaluating this is the test.
      channel = let
        version = lib.removeSuffix "\n" (builtins.readFile ./VERSION);
        unstable = lib.hasSuffix "-unstable" version;
        follows = (builtins.fromJSON (builtins.unsafeDiscardStringContext inputs.self.lib.configLock)).nodes.succubi-os.original.ref or "main";
      in assert lib.assertMsg (builtins.match "[0-9]+\\.[0-9]+\\.[0-9]+(-unstable)?" version != null) "VERSION is ${version}, not like 0.0.2 or 0.0.2-unstable";
        assert lib.assertMsg (follows == (if unstable then "dev" else "main")) "VERSION is ${version}, and templates/config/flake.nix follows ${follows}";
        nixpkgs.legacyPackages.${system}.runCommand "channel" { } "touch $out";

      # The .nix files, read by two linters (tests/lint.nix): arguments
      # and bindings nothing uses, and code Nix has a plainer way to
      # write.
      lint = import ./tests/lint.nix { pkgs = nixpkgs.legacyPackages.${system}; };
    };
  };
}
