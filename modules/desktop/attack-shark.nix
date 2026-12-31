{ pkgs, username, ... }:

# Attack Shark's X3 mouse and X68 HE keyboard. Both work as they are; this
# is for their settings, which the vendor's own programs change on Windows.
# See docs/attack-shark.md.
#
#  - The mouse has an app, "Attack Shark X3" in the launcher, and a
#    command, `attack-shark-x3-cli` (attack-shark/package.nix).
#  - The keyboard is set up on a web page, in a Chromium-based browser
#    (home/apps/helium.nix), which talks to it over WebHID.
#
# Settings are kept in the devices themselves.
{
  # Lets the logged-in user open the devices' HID nodes, which are
  # root-only otherwise: the app finds no mouse it can open, and the web
  # page can't connect to the keyboard.
  #
  # As a rules file of its own, not services.udev.extraRules: that ends up
  # in 99-local.rules, and the uaccess tag is only acted on by a rule that
  # runs before 73-seat-late.rules.
  services.udev.packages = [
    (pkgs.writeTextFile {
      name = "attack-shark-udev-rules";
      destination = "/lib/udev/rules.d/60-attack-shark.rules";
      text = ''
        # X3 mouse: its 2.4 GHz receiver, and on its cable
        KERNEL=="hidraw*", SUBSYSTEMS=="usb", ATTRS{idVendor}=="1d57", ATTRS{idProduct}=="fa60", TAG+="uaccess"
        KERNEL=="hidraw*", SUBSYSTEMS=="usb", ATTRS{idVendor}=="1d57", ATTRS{idProduct}=="fa61", TAG+="uaccess"
        # X68 HE keyboard
        KERNEL=="hidraw*", SUBSYSTEMS=="usb", ATTRS{idVendor}=="3151", ATTRS{idProduct}=="502d", TAG+="uaccess"
      '';
    })
  ];

  home-manager.users.${username}.home.packages = [
    (pkgs.callPackage ./attack-shark/package.nix { })
  ];
}
