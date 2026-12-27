# SuccubiOS's own wallpaper: the logo (./succubus.svg) on a dark gradient.
# What a new install starts on (home/hyprland.nix puts it in the
# wallpapers folder, home/first-wallpaper.nix picks it), and what the
# shell shows while no wallpaper is chosen (home/caelestia.nix).
{ pkgs }:

pkgs.runCommand "succubios-wallpaper.png" { nativeBuildInputs = [ pkgs.imagemagick ]; } ''
  sed 's/"#000"/"#b4c7ed"/g' ${./succubus.svg} > logo.svg
  magick -size 3840x2160 radial-gradient:'#1a2440'-'#04060b' \
    \( -background none -density 1800 logo.svg -resize 1100x1100 \) \
    -gravity center -composite -depth 8 $out
''
