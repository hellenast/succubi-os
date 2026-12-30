{
  # SuccubiOS's defaults: what a machine gets unless its config repo says
  # otherwise. A config repo (flake.nix's machinesOf; templates/config has
  # its skeleton) can set any of these for all its machines, in a
  # variables.nix and a user.json of its own, and for one machine in that
  # machine's hosts/<name>/variables.nix and user.json, which also hold
  # what only a machine can say: laptop or not, GPUs, disk, keyboard,
  # monitors, modules left out (hosts/example here has them all). The
  # machine's hostname is its folder's name. flake.nix merges them, the
  # machine's last, and threads the result into every module as
  # specialArgs. See docs/machines.md.

  # --- Who uses the machine ---
  # The five settings a user.json holds: JSON rather than Nix, so that a
  # tool can write it (the installer, and `succubi-settings`,
  # modules/system/settings.nix). These are what's used where no
  # user.json says.
  # - username: the login name. Chosen when installing; changing it on an
  #   installed machine would leave the home folder and everything in it
  #   behind under the old name.
  # - userDescription: the name shown for it (users.users.*.description).
  # - timeZone: as `timedatectl list-timezones` lists them.
  # - defaultLocale: the language and formats, as `localectl list-locales`
  #   lists them.
  # - sshAuthorizedKeys: public keys that may log in to the machine over
  #   SSH, as the user and as root (system/ssh.nix): the contents of an
  #   ~/.ssh/id_ed25519.pub, say. Empty: no SSH server.
  username = "user";
  userDescription = "User";
  timeZone = "UTC";
  defaultLocale = "en_US.UTF-8";
  sshAuthorizedKeys = [ ];

  # --- Appearance ---
  # Cursor theme, applied both via home-manager (GTK/X11, modules/home/default.nix)
  # and natively in Hyprland (modules/home/hyprland.nix). Must be a theme
  # pkgs.bibata-cursors provides — or swap the package too for another theme.
  cursorTheme = "Bibata-Modern-Ice";
  cursorSize = 24;
  # The wallpaper a fresh install starts with, so it has a colour scheme
  # from the first login: a file in ~/Pictures/Wallpapers. This one is
  # SuccubiOS's own, the logo on a dark gradient, which home/hyprland.nix
  # puts there. A config repo with wallpapers of its own names one of them
  # instead, and brings it there itself: until it has, the machine starts
  # on SuccubiOS's own, and moves to the named one when it finds it
  # (home/first-wallpaper.nix). Once a wallpaper has been chosen in the
  # shell, this changes nothing.
  defaultWallpaper = "succubios.png";

  # --- Text from the screen ---
  # The languages Super+Shift+T reads (home/apps/ocr.nix), as tesseract
  # names them, joined with "+": "deu+eng". `tesseract --list-langs` lists
  # them. One written with accents goes before English, which otherwise
  # wins every word and drops them.
  ocrLanguages = "eng";

  # --- Low memory ---
  # For a machine with little RAM (4 GiB or so): a bigger zram
  # and earlyoom stepping in sooner (system/memory.nix), and Hyprland as the shell's game mode sets it: no
  # animations, blur, shadows, gaps or rounding, and near-opaque windows
  # since there's no blur behind them (home/hyprland.nix). Off
  # unless the machine turns it on in its own variables.nix, which is
  # what the installer's "Low-end PC" does (it suggests it for a
  # computer with under 6 GB).
  lowMemory = false;

  # --- Working on the OS ---
  # A checkout of SuccubiOS on the machine, for a config repo's machines
  # (flake.nix's machinesOf): `deploy` builds the OS from it, with what's
  # committed there and what isn't, instead of the commit the config
  # repo's flake.lock pins, and the bar counts what isn't deployed in it
  # (system/nix.nix). "~/src/succubi-os", say. "" on a machine nobody works on
  # the OS from, which is nearly all of them.
  osCheckout = "";

  # Whether a setting saved from the settings window, or with
  # `succubi-settings`, is committed in the config repo right away: the
  # file it was saved in and nothing else, on this machine only (nothing
  # is pushed). Most people never commit anything there themselves, and
  # the bar would go on saying the system runs uncommitted changes. false
  # for someone who'd rather write their own commits.
  commitSettings = true;

  # --- Browser ---
  # The spaces Zen is given, in sidebar order: none, so a new install's
  # browser is as Zen ships it, with nothing pinned. A config repo's
  # variables.nix lists its own, each with a container of the same name
  # (its own cookies and logins) and its essentials, the sites pinned at
  # the top:
  #
  #   zenSpaces = [
  #     {
  #       name = "Work";
  #       icon = "💼";
  #       id = "00000000-0000-4000-8000-000000000001";
  #       container = { color = "blue"; icon = "briefcase"; };
  #       essentials = [ "https://mail.example.org/" ];
  #     }
  #   ];
  #
  # home/apps/zen.nix has how they're written into the profile, and what
  # `id` is for: `uuidgen` gives a new one.
  zenSpaces = [ ];

  # --- Roblox ---
  # The frame rate cap while Roblox's own "Maximum Frame Rate" setting is
  # on Default, on a machine with gaming/roblox.nix: the highest that
  # setting offers. The main monitor's refresh rate is the usual choice.
  robloxFpsCap = 240;

  # --- Windows VM ---
  # virtualisation/windows-vm.nix's VM, on a machine that has that module:
  # what's set here goes over the module's own values, which it lists and
  # explains. For example, a bigger VM that starts at boot and owns a USB
  # device (its `lsusb` ID):
  #   windowsVm = { memory = 12; startAtBoot = true; usb = [ "1234:abcd" ]; };
  windowsVm = { };

  # --- Environments ---
  # Work kept apart from everything else: each name is an environment, with
  # the folders (under the home folder, and everything inside them) that
  # belong to it. Inside those folders, and only there, its own tokens, npm
  # registries, Claude account, Azure sign-in and Kubernetes clusters are
  # the ones in use; outside, none of them are. See docs/environments.md.
  # None by default: a machine that has one sets it in its own
  # variables.nix, for example
  #   environments.work.folders = [ "projects/work" ];
  environments = { };

  # --- Backups and Proton Drive sync (system/backup.nix) ---
  # Extra folders backed up nightly alongside the home folder and age key
  # (e.g. "/var/lib/my-service"). Missing paths are skipped.
  backupPaths = [ ];
  # Extra restic exclude patterns on top of backup.nix's defaults ("~/" is
  # expanded to the user's home folder).
  backupExcludes = [ ];
  # Folders synced from Proton Drive on every deploy (`drive-sync`).
  backupSyncFolders = [
    { name = "Wallpapers"; remote = "/my-files/Wallpapers"; local = "$HOME/Pictures/Wallpapers"; }
  ];
}
