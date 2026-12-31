# Every NixOS module, grouped by area — see docs/modules.md for what each
# one does. Every machine gets all of them, except the ones its
# hosts/<name>/variables.nix lists in disabledModules (docs/machines.md).
# Where a module depends on another one, it says so next to its line;
# fresh-install.sh's module picker follows the same dependencies
# (MODULE_NEEDS there), so a new one goes in both places.
#
# The user's own desktop/apps/dotfiles (home-manager) live in ./home and are
# wired up in flake.nix, not here, as is each machine's
# hosts/<name>/hardware-configuration.nix.
{
  imports = [
    # --- System: disk, boot, hardware, core services ---
    ./system/disko.nix
    ./system/boot.nix
    ./system/branding.nix
    ./system/gpu.nix
    ./system/hardware.nix
    ./system/base.nix
    ./system/nix.nix
    # Needs system/nix.nix: its menu's Deploy runs `deploy`.
    ./system/settings.nix
    ./system/memory.nix
    ./system/scheduler.nix
    ./system/power.nix
    ./system/disk-health.nix
    # Hourly snapshots of /home on the disk (docs/snapshots.md).
    ./system/snapshots.nix
    # Nightly encrypted backups to Proton Drive + folder sync (docs/backups.md).
    ./system/backup.nix
    # An SSH server for the keys in sshAuthorizedKeys; none while that
    # list is empty.
    ./system/ssh.nix
    # Master-machine tool (`deploy-laptops`) to update other machines in hosts/
    # over SSH. Only active when sshAuthorizedKeys is empty.
    ./system/deploy-laptops.nix
    # Needed by network/protonvpn.nix and network/home-network.nix.
    # fresh-install.sh leaves them out if it can't find the age key (docs/installing.md).
    ./system/secrets.nix

    # --- Desktop session ---
    ./desktop/session.nix
    ./desktop/audio.nix
    ./desktop/caelestia.nix
    ./desktop/thunar.nix
    # AppImages open with a double click.
    ./desktop/appimage.nix
    ./desktop/disks.nix
    ./desktop/system-monitor.nix
    # Needed by gaming/roblox.nix (a Flatpak install).
    ./desktop/flatpak.nix
    # Bazaar, a store for Flathub. Needs desktop/flatpak.nix.
    ./desktop/flatpak-store.nix
    # Its binds go into home/hyprland.nix's Hyprland config.
    ./desktop/macropad.nix
    # An Attack Shark mouse's and keyboard's settings.
    ./desktop/attack-shark.nix
    # A soundboard: sound files into a virtual microphone. Needs
    # desktop/audio.nix's PipeWire.
    ./desktop/soundpad.nix
    # An equalizer and microphone effects. Needs desktop/audio.nix's
    # PipeWire.
    ./desktop/easyeffects.nix

    # --- Apps ---
    ./apps/dev.nix
    ./apps/ai.nix
    # Talking to Claude and to Gemini out loud, a module each. Both need
    # apps/ai.nix, whose commands answer, and desktop/audio.nix's PipeWire.
    ./apps/voice-claude.nix
    ./apps/voice-gemini.nix

    # --- Gaming ---
    ./gaming/steam.nix
    # The Epic, GOG and Amazon libraries. Its GameMode and MangoHud
    # switches use what gaming/steam.nix sets up, but Heroic itself works
    # without it.
    ./gaming/heroic.nix
    # Proton and Wine builds for those two: only useful with
    # gaming/steam.nix or gaming/heroic.nix.
    ./gaming/protonplus.nix
    ./gaming/bottles.nix
    ./gaming/minecraft.nix
    ./gaming/roblox.nix
    # Its anti-AFK toggle is for Roblox, and only there with
    # gaming/roblox.nix.
    ./gaming/crossmacro.nix
    ./gaming/input-remapper.nix
    ./gaming/openrazer.nix
    # An AMD graphics card's fans, power limit, clocks and voltage; does
    # nothing on a machine without one.
    ./gaming/lact.nix
    # Needs gaming/steam.nix: trainers run inside Steam's Proton games.
    ./gaming/trainers.nix
    # ALVR streams SteamVR, so this is only useful with gaming/steam.nix.
    ./gaming/vr.nix
    # Unity Hub, ALCOM and Blender, for making VRChat avatars.
    ./gaming/vrchat-avatars.nix

    # --- VMs and containers ---
    # A Windows 10 VM, for programs Wine can't run.
    ./virtualisation/windows-vm.nix
    ./virtualisation/waydroid.nix

    # --- Network ---
    ./network/protonvpn.nix
    # Its launcher runs Vesktop, from home/apps/vesktop.nix.
    ./network/tor.nix
    # Restricts laptop SSH/mDNS/Steam discovery to trusted home Wi-Fi networks.
    # Needs system/secrets.nix.
    ./network/home-network.nix
    # Private mesh VPN with a default-deny firewall chain on tailscale0.
    ./network/tailscale.nix
    # Continuous peer-to-peer file synchronisation.
    ./network/syncthing.nix
  ];
}
