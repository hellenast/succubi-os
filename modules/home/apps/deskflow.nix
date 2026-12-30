{ pkgs, ... }:

# Deskflow: shares one keyboard and mouse across computers on the same
# network (a Synergy fork, with Wayland support).
{
  home.packages = [ pkgs.deskflow ];
}
