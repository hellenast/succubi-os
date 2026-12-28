{ pkgs, username, ... }:

# Bottles, a Wine prefix manager, for Windows apps and games without a
# Linux build. Each app gets its own isolated prefix.
{
  # Wine runs 32-bit programs, which need 32-bit graphics drivers and
  # sound. (gaming/steam.nix has both too, from NixOS's Steam module.)
  hardware.graphics.enable32Bit = true;
  services.pipewire.alsa.support32Bit = true;

  home-manager.users.${username}.home.packages = [
    # removeWarningPopup: upstream only supports its Flatpak, so the
    # nixpkgs build otherwise shows an "Unsupported Environment" dialog on
    # every launch. It's only a warning; this build works fine.
    (pkgs.bottles.override { removeWarningPopup = true; })
  ];
}
