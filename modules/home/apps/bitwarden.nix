{ pkgs, ... }:

# Bitwarden, the password manager's desktop app.
{
  home.packages = [ pkgs.bitwarden-desktop ];
}
