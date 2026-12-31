{
  lib,
  rustPlatform,
  fetchFromGitHub,
  pkg-config,
  wrapGAppsHook4,
  gtk4,
  libadwaita,
  udev,
}:

# Settings for the Attack Shark X3 mouse, by its community rather than its
# vendor: `attack-shark-x3-gui` is the window, `attack-shark-x3-cli` the
# command line. See desktop/attack-shark.nix.
#
# Not in nixpkgs, so it's built here from the release's source.
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "attack-shark-x3";
  version = "0.2.1";

  src = fetchFromGitHub {
    owner = "driverannual";
    repo = "attacksharkx3linuxsoftware";
    tag = "v${finalAttrs.version}";
    hash = "sha256-Eneur05RTe/7lP+TY6ViKTaarWO941v5mw19hMSAAlA=";
  };

  cargoHash = "sha256-ytN/Ibh7+z7KeeD/2Qa0QHThSeGzskbtJp6baL7yd34=";

  nativeBuildInputs = [ pkg-config wrapGAppsHook4 ];
  buildInputs = [ gtk4 libadwaita udev ];

  # What upstream's scripts/install.sh puts in place besides the programs.
  # Its udev rules aren't: desktop/attack-shark.nix has its own.
  postInstall = ''
    app=io.github.driverannual.attacksharkx3linuxsoftware
    install -Dm644 assets/$app.desktop -t $out/share/applications
    install -Dm644 assets/$app.metainfo.xml -t $out/share/metainfo
    mkdir -p $out/share/icons
    cp -r assets/icons/hicolor $out/share/icons/hicolor
  '';

  meta = {
    description = "Settings for the Attack Shark X3 mouse";
    homepage = "https://github.com/driverannual/attacksharkx3linuxsoftware";
    license = lib.licenses.gpl3Plus;
    mainProgram = "attack-shark-x3-gui";
    platforms = lib.platforms.linux;
  };
})
