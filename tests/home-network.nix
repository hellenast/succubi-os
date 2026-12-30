# modules/network/home-network.nix on machines with and without what it
# reads: system/secrets.nix, and the list of home Wi-Fi names in the config
# repo's secrets/home-network.yaml.
#
#   nix build .#checks.x86_64-linux.home-network -L
#
# It once set a sops option on every machine, and one without
# system/secrets.nix, a desktop included, no longer evaluated: no deploy
# worked there. A laptop with secrets but no list failed too. So each kind
# of machine is evaluated here, with only the modules this one needs.
{ pkgs, inputs, module ? ../modules/network/home-network.nix }:

let
  inherit (pkgs) lib;

  machine = { isLaptop, secrets, list }: (import (pkgs.path + "/nixos/lib/eval-config.nix") {
    system = null;
    specialArgs = {
      inherit inputs isLaptop;
      # A folder with a list, or one without.
      configRoot = if list then ./home-network else ./secrets;
    };
    modules = [
      module
      { nixpkgs.pkgs = pkgs; system.stateVersion = lib.trivial.release; }
    ] ++ lib.optional secrets ../modules/system/secrets.nix;
  }).config;

  # What a machine makes of the module: whether it closes the ports away
  # from home, and whether it says that it can't.
  outcome = args: let config = machine args; in {
    closes = !config.services.openssh.openFirewall
      && lib.hasInfix "nixos-fw-home" config.networking.firewall.extraCommands;
    warns = lib.any (lib.hasInfix "home-network.nix") config.warnings;
  };

  tests = {
    testDesktopWithoutSecrets = {
      expr = outcome { isLaptop = false; secrets = false; list = false; };
      expected = { closes = false; warns = false; };
    };
    testDesktopWithSecrets = {
      expr = outcome { isLaptop = false; secrets = true; list = true; };
      expected = { closes = false; warns = false; };
    };
    testLaptopWithoutSecrets = {
      expr = outcome { isLaptop = true; secrets = false; list = false; };
      expected = { closes = false; warns = true; };
    };
    testLaptopWithoutList = {
      expr = outcome { isLaptop = true; secrets = true; list = false; };
      expected = { closes = false; warns = true; };
    };
    testLaptopWithList = {
      expr = outcome { isLaptop = true; secrets = true; list = true; };
      expected = { closes = true; warns = false; };
    };
  };

  failures = lib.runTests tests;
in
if failures == [ ] then pkgs.runCommand "home-network-test" { } ''
  echo "ok: ${toString (lib.length (lib.attrNames tests))} kinds of machine"
  touch $out
'' else throw "home-network: ${lib.generators.toPretty { } failures}"
