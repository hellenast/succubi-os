{ pkgs, username, ... }:

# EasyEffects: an equalizer and other effects for what's played, and noise
# reduction and the like for the microphone, on any headset or speakers.
# Stands in for the vendors' own programs (JBL's QuantumENGINE, for one),
# which are for Windows.
#
# Not started with the session: effects apply while it runs, and it puts
# itself between the apps and the speakers, which is for the user to turn
# on.
{
  home-manager.users.${username}.home.packages = [ pkgs.easyeffects ];
}
