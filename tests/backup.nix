# modules/system/backup.nix on machines with and without
# system/disk-health.nix, whose health icon it has a line in.
#
#   nix build .#checks.x86_64-linux.backup -L
#
# It once set disk-health's option whether or not that module was there,
# and a machine that left it out no longer evaluated. Both kinds are
# evaluated here, with only the modules this one needs.
{ pkgs, module ? ../modules/system/backup.nix }:

let
  inherit (pkgs) lib;

  machine = diskHealth: (import (pkgs.path + "/nixos/lib/eval-config.nix") {
    system = null;
    specialArgs = {
      username = "tester";
      hostname = "machine";
      backupPaths = [ ];
      backupExcludes = [ ];
      backupSyncFolders = [ ];
    };
    modules = [
      module
      {
        nixpkgs.pkgs = pkgs;
        system.stateVersion = lib.trivial.release;
        fileSystems."/" = { device = "/dev/disk/by-label/root"; fsType = "btrfs"; };
        users.users.tester.isNormalUser = true;
      }
      # What it sets of system/nix.nix's, a module no machine is without.
      { options.succubios.sync = lib.mkOption { type = lib.types.raw; }; }
    ] ++ lib.optional diskHealth ../modules/system/disk-health.nix;
  }).config;

  # Whether the backup is there, whether the icon has its line, and
  # whether it has the icon look again: only with an icon to do so.
  outcome = diskHealth: let
    config = machine diskHealth;
    backup = config.systemd.services.backup;
  in {
    backsUp = lib.hasSuffix "/bin/backup run" backup.serviceConfig.ExecStart;
    checks = lib.length (config.succubios.health.checks or [ ]);
    asks = lib.hasInfix "system-health.service"
      (toString ((backup.serviceConfig.ExecStartPre or [ ]) ++ backup.onSuccess ++ backup.onFailure));
  };

  failures = lib.runTests {
    testWithDiskHealth = {
      expr = outcome true;
      expected = { backsUp = true; checks = 1; asks = true; };
    };
    testWithoutDiskHealth = {
      expr = outcome false;
      expected = { backsUp = true; checks = 0; asks = false; };
    };
  };
in
if failures == [ ] then pkgs.runCommand "backup-test" { } ''
  echo "ok: with and without system/disk-health.nix"
  touch $out
'' else throw "backup: ${lib.generators.toPretty { } failures}"
