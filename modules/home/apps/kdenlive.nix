{ pkgs, ... }:

# Kdenlive, a video editor: a timeline with several video and audio
# tracks, cuts and transitions, effects with keyframes, colour correction,
# titles, and rendering with the graphics card's encoder. It opens the
# screen recorder's files as they are (H.264 and AAC; the shell's
# utilities panel, home/caelestia.nix), and edits on smaller copies
# ("proxy clips", in its settings) on a machine too slow for the
# originals.
#
# A module of its own, not one more of apps/media.nix's: with the
# libraries it brings (MLT, the KDE frameworks) it's several times what
# the rest of that file comes to, for something not every machine edits
# videos on.
#
# It keeps its own colours (dark, from its first start) and not the
# desktop's scheme: it draws most of its window itself, and with the
# desktop's Qt theme only the buttons and menus around that would follow.
{
  home.packages = [ pkgs.kdePackages.kdenlive ];
}
