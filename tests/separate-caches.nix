# modules/system/snapshots.nix: ~/.cache and the Proton builds made
# subvolumes of their own at boot, in a small VM with /home on btrfs.
#
#   nix build .#checks.x86_64-linux.separate-caches -L
#
# Apps have files open in ~/.cache from the login on, so this checks that
# nothing moves while the user is logged in, and that a reboot does it
# before their session starts: here one that starts by itself at boot, as
# on a machine that logs in without asking.
{ pkgs }:

let
  username = "tester";
in
pkgs.testers.runNixOSTest {
  name = "separate-caches";

  node.specialArgs = { inherit username; };

  nodes.machine = {
    imports = [ ../modules/system/snapshots.nix ];
    virtualisation.emptyDiskImages = [ 1024 ];
    virtualisation.fileSystems."/home" = {
      device = "/dev/vdb";
      fsType = "btrfs";
      autoFormat = true;
    };
    users.users.${username} = { isNormalUser = true; uid = 1000; };
  };

  testScript = ''
    home = "/home/${username}"
    folders = [f"{home}/.cache", f"{home}/.config/heroic/tools"]

    def user(command):
        return machine.succeed(f"su ${username} -c '{command}'")

    def inode(folder):
        return machine.succeed(f"stat -c %i {folder}").strip()

    def check_files():
        for folder in folders:
            machine.succeed(f"cd {folder} && sha256sum -c sums")
            machine.succeed(f"test -x {folder}/app/run && test -L {folder}/app/link")
            assert machine.succeed(f"stat -c '%U %a' {folder}").strip() == "${username} 700"
        machine.succeed(f"test -z \"$(find {home} -name '*.separate-caches')\"")

    machine.wait_for_unit("multi-user.target")
    machine.succeed(f"install -d -o ${username} -g users -m 700 {home}")
    for folder in folders:
        user(f"mkdir -p {folder}/app && chmod 700 {folder}")
        user(f"head -c 3M /dev/urandom > {folder}/app/big && echo small > {folder}/app/run")
        user(f"chmod +x {folder}/app/run && ln -s run {folder}/app/link")
        user(f"cd {folder} && sha256sum app/big app/run > sums")

    with subtest("nothing moves while the user is logged in"):
        machine.succeed("loginctl enable-linger ${username}")
        machine.wait_for_unit("user@1000.service")
        machine.succeed("systemctl start separate-caches")
        for folder in folders:
            assert inode(folder) != "256"
        check_files()

    with subtest("a reboot moves them, before the session starts"):
        # What a run cut short leaves: half a copy.
        user(f"${pkgs.btrfs-progs}/bin/btrfs subvolume create {home}/.cache.separate-caches")
        user(f"echo half > {home}/.cache.separate-caches/half")
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("user@1000.service")
        machine.wait_for_unit("multi-user.target")
        for folder in folders:
            assert inode(folder) == "256", inode(folder)
        check_files()
        machine.fail(f"test -e {home}/.cache/half")
        # Nothing that isn't there is made.
        machine.fail(f"test -e {home}/.local/share/Steam")

    with subtest("the old folder a cut-short run left is removed"):
        user(f"mkdir -p {home}/.cache.separate-caches/app")
        machine.succeed("systemctl start separate-caches")
        check_files()

    with subtest("a snapshot has neither"):
        # tmpfiles only makes it a subvolume where / is btrfs too.
        machine.succeed("rmdir /home/.snapshots && ${pkgs.btrfs-progs}/bin/btrfs subvolume create /home/.snapshots")
        machine.succeed("snapper -c home create")
        machine.succeed("test -d /home/.snapshots/1/snapshot/${username}/.config")
        machine.succeed("test -z \"$(find /home/.snapshots/1/snapshot -name big)\"")
  '';
}
