{ pkgs, ... }:

{
  # ALVR streams SteamVR games (Beat Saber, VRChat, ...) from this PC to a
  # standalone headset (Quest, etc.) over Wi-Fi. Steam (steam.nix) runs the
  # games; ALVR only carries video and tracking between them and the
  # headset. openFirewall opens 9943/9944 TCP+UDP for the server and client
  # discovery. Headset pairing is manual — see docs/gaming.md.
  programs.alvr = {
    enable = true;
    openFirewall = true;

    # ALVR builds a copy of ffmpeg 6.0 for itself, which no longer compiles
    # against the software AV1 encoder (SVT-AV1 4) in the nixpkgs of
    # flake.lock (2026-12-16). Built without that encoder here, as nixpkgs
    # itself does from two days later (its 68fb9b5). The same thing twice
    # once flake.lock has that fix: delete it then.
    package = pkgs.alvr.override {
      ffmpeg-alvr = pkgs.alvr.ffmpeg-alvr.override {
        ffmpeg_6 = pkgs.ffmpeg_6.override { withSvtav1 = false; };
      };
    };
  };
}
