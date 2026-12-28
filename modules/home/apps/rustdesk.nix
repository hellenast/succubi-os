{ pkgs, ... }:

# RustDesk: remote desktop, into this machine or out of it.
{
  home.packages = [ pkgs.rustdesk-flutter ];
}
