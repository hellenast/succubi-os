{ pkgs, inputs, username, ... }:

# Minecraft, both editions. Sign-in and game downloads happen inside the
# launchers on first use — see docs/gaming.md.
let
  bedrock = inputs.bedrock-on-linux.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  # For 32-bit games and launchers under Proton and Wine.
  hardware.graphics.enable32Bit = true;
  services.pipewire.alsa.support32Bit = true;

  environment.systemPackages = [
    # Java Edition: Prism Launcher (FOSS, MultiMC-derived). Brings its own
    # JRE and per-instance mod loaders (Fabric/Forge/...), so no JDK needed.
    pkgs.prismlauncher

    # Bedrock Edition: bedrock-on-linux (flake input) runs the real Windows
    # (GDK) build under steam-run/Proton, with native Xbox sign-in. It ships
    # no game files; the first run downloads the game from Microsoft.
    # mcpelauncher and Waydroid both crash with it —
    # docs/gaming.md has the details, in case either gets fixed upstream.
    bedrock
  ];

  # In the launcher, Prism Launcher is "Minecraft Launcher", with Minecraft's
  # grass block, and bedrock-on-linux is "Minecraft Bedrock", with a block of
  # bedrock drawn to go with it (bedrock.svg). How: home/apps/launcher-entry.nix,
  # and vesktop.nix there.
  home-manager.users.${username}.xdg.dataFile = {
    "icons/hicolor/scalable/apps/minecraft.svg".source =
      "${pkgs.papirus-icon-theme}/share/icons/Papirus/64x64/apps/minecraft.svg";
    "icons/hicolor/scalable/apps/minecraft-bedrock.svg".source = ./bedrock.svg;
    "applications/bedrock-on-linux.desktop".source = import ../home/apps/launcher-entry.nix {
      inherit pkgs;
      package = bedrock;
      name = "bedrock-on-linux";
      from = { name = "BedrockOnLinux"; icon = "bedrock-on-linux"; };
      to = { name = "Minecraft Bedrock"; icon = "minecraft-bedrock"; };
    };
    "applications/org.prismlauncher.PrismLauncher.desktop".source = import ../home/apps/launcher-entry.nix {
      inherit pkgs;
      package = pkgs.prismlauncher;
      name = "org.prismlauncher.PrismLauncher";
      from = { name = "Prism Launcher"; icon = "org.prismlauncher.PrismLauncher"; };
      to = { name = "Minecraft Launcher"; icon = "minecraft"; };
    };
  };
}
