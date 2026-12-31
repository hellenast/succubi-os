# example-laptop-nvidia: nobody's machine, a laptop with an AMD processor
# and an NVIDIA card as its only GPU. With hosts/example and
# hosts/example-laptop-intel, what the install stick and the tests are
# built from: between them they cover AMD and Intel, NVIDIA, laptops and
# desktops. A new machine starts from hosts/example, whatever it is.
{
  # --- Hardware ---
  # Laptop features: battery, brightness, lid, suspend.
  isLaptop = true;
  # The machine's maker, for its own platform controls: "asus" turns on
  # asusd (fan profiles, battery charge limit; system/power.nix). "" for
  # none.
  vendor = "asus";
  # "amd" or "intel".
  cpu = "amd";
  # Every GPU vendor in the machine: "amd", "intel" and/or "nvidia".
  gpus = [ "nvidia" ];
  # PCI addresses for NVIDIA PRIME; only machines with NVIDIA next to
  # another GPU need them.
  gpuBusIds = { };
  # The disk fresh-install.sh installs on (modules/system/disko.nix). It
  # sets this to the disk picked during the install.
  disk = "/dev/disk/by-id/example-laptop-nvidia";

  # --- Memory ---
  # A low-end machine (4 GiB of RAM or so): variables.nix has what that
  # changes. fresh-install.sh asks, and sets this.
  lowMemory = false;

  # --- SSH host key ---
  # The machine's SSH host key (/etc/ssh/ssh_host_ed25519_key.pub), for
  # the machines that log in to it to check it by (system/ssh.nix).
  # fresh-install.sh sets it on a machine that runs an SSH server (one
  # with sshAuthorizedKeys in its user.json). null: not pinned.
  sshHostKey = null;

  # --- Keyboard ---
  # TTY keymap (`localectl list-keymaps`): plain virtual consoles, and the
  # LUKS passphrase prompt (system/base.nix).
  consoleKeyMap = "br-abnt2";
  # Hyprland's XKB layout, variant and model.
  keyboardLayout = "br";
  keyboardVariant = "";
  keyboardModel = "abnt2";

  # --- Monitors ---
  # Laid out automatically; list them here to pin a mode, position or
  # scale, as in
  #   { output = "DP-1"; mode = "2560x1440@144"; position = "0x0"; scale = 1; }
  monitors = [ { output = "eDP-1"; mode = "preferred"; position = "0x0"; scale = 1; } ];

  # --- Modules ---
  # Files in modules/ this machine leaves out. fresh-install.sh's module
  # picker writes this; docs/modules.md says what each one is.
  disabledModules = [
    "system/secrets.nix"                # secrets encrypted for an age key of your own (docs/secrets.md)
    "system/backup.nix"                 # nightly encrypted backups and folder sync with Proton Drive (docs/backups.md)
    "system/deploy-laptops.nix"         # deploy other machines in hosts/ over SSH from a master machine
    "network/protonvpn.nix"             # needs a ProtonVPN account, kept in those secrets
    "network/tor.nix"                   # a Tor daemon, for one launcher
    "network/home-network.nix"          # restrict laptop SSH/mDNS/Steam discovery to home Wi-Fi (docs/home-network.md)
    "network/tailscale.nix"             # Tailscale mesh VPN with default-deny tailnet firewall
    "network/syncthing.nix"             # peer-to-peer file synchronisation
    "desktop/macropad.nix"              # for one model of macro pad
    "desktop/attack-shark.nix"          # for one mouse and one keyboard of Attack Shark's
    "desktop/soundpad.nix"              # a soundboard and its daemon
    "desktop/easyeffects.nix"           # an equalizer and microphone effects
    "apps/voice-claude.nix"             # talking to Claude out loud: a 2 GB download, and a subscription
    "apps/voice-gemini.nix"             # the same with Gemini
    "gaming/heroic.nix"                 # the Epic, GOG and Amazon libraries
    "gaming/minecraft.nix"
    "gaming/roblox.nix"
    "gaming/crossmacro.nix"             # macros
    "gaming/input-remapper.nix"         # remaps the keys of keypads and mice
    "gaming/openrazer.nix"              # Razer devices' lighting
    "gaming/lact.nix"                   # an AMD graphics card's fans, power limit and clocks
    "gaming/trainers.nix"               # game trainers
    "gaming/vr.nix"                     # ALVR needs a GPU that can render VR
    "gaming/vrchat-avatars.nix"         # Unity Hub, Blender, ALCOM
    "virtualisation/windows-vm.nix"     # a Windows 10 VM, with 8 GiB of RAM while it runs
    "virtualisation/waydroid.nix"       # Android apps: wants 8 GiB of RAM or more
    "home/apps/spotify.nix"             # Spotify, in the scheme's colours
    "home/apps/deskflow.nix"            # share keyboard and mouse across computers on the network
  ];
}
