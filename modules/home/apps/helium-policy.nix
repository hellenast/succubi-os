{ config, pkgs, lib, username, ... }:

# The system's half of home/apps/helium.nix: Helium's policy file, with the
# extensions it installs by itself and the filter lists of its built-in
# uBlock Origin (home/apps/browser-extensions.nix has both lists). A
# Chromium-based browser only reads policies from /etc, so this is a system
# module, joined to every machine by flake.nix next to the home modules. On
# a machine without Helium it does nothing.
let
  home = config.home-manager.users.${username};
  helium = (home.programs.helium or { }).enable or false;
  inherit (home.succubios) browser;

  # The address Helium knows the Chrome Web Store's update server by. It
  # asks its own services for an extension that has it, which pass the
  # question on to the store without saying who asks; an extension with the
  # store's real address would be asked for there directly, and the store
  # doesn't answer a browser that doesn't say its version, which Helium
  # doesn't. A policy has to name an address, so it names this one.
  storeAddress = "https://update-url-to-be-replaced.qjz9zk";

  # uBlock Origin as Helium has it built in.
  ublock = "blockjmkbacgjkknlgpkjjiijinjdanf";

  policies = pkgs.writeText "helium-policies.json" (builtins.toJSON {
    # "normal_installed": installed without asking, and can be switched off
    # in helium://extensions, but not removed while it's on the list.
    ExtensionSettings = lib.mapAttrs' (_: extension: lib.nameValuePair extension.chromium {
      installation_mode = "normal_installed";
      update_url = storeAddress;
    }) (lib.filterAttrs (_: extension: extension.chromium != null) browser.extensions);

    # Read by uBlock at every start, in place of what it had: a list
    # switched on by hand in its dashboard is off again at the next start.
    "3rdparty".extensions.${ublock}.toOverwrite.filterLists = browser.ublockLists;
  });
in
{
  # Helium only fetches extensions once its own services are accepted, on
  # the screen its first start shows: until then the ones here wait.
  #
  # The store's address above is Helium's own, and nothing says it stays:
  # were it to change, the extensions would stop installing and updating
  # with no error anywhere. So the file is only made from a Helium that
  # still has it, and the build fails with one that doesn't.
  environment.etc."chromium/policies/managed/succubios-helium.json" = lib.mkIf helium {
    source = pkgs.runCommand "helium-policies-checked.json" { } ''
      if ! grep -q -a -F ${lib.escapeShellArg storeAddress} ${home.programs.helium.package}/opt/helium/helium; then
        echo "home/apps/helium-policy.nix: this Helium no longer knows the Chrome Web Store as" >&2
        echo "${storeAddress}: its extensions would never install." >&2
        echo "Its proxy-extension-downloads patch has the address it uses now." >&2
        exit 1
      fi
      cp ${policies} $out
    '';
  };
}
