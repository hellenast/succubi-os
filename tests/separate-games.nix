# modules/system/snapshots.nix: Steam's and Heroic's games in a subvolume of
# their own, so that the snapshots of /home don't hold them, in a small VM
# with /home on btrfs and the real snapper.
#
#   nix build .#checks.x86_64-linux.separate-games -L
#
# It moves people's games and deletes the folders they were in, so this
# checks that every file arrives, that nothing moves while Steam is open,
# that a run cut short is made good by the next, and that the saves stay
# in the snapshots.
{ pkgs }:

let
  username = "tester";
  # A process by Steam's name.
  steam = pkgs.writeShellScriptBin "steam" "while true; do sleep 1; done";
in
pkgs.testers.runNixOSTest {
  name = "separate-games";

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
    apps = f"{home}/.local/share/Steam/steamapps"
    library = f"{home}/Games/Library"
    heroic = f"{home}/.config/heroic/config.json"
    folders = ["common", "downloading", "temp", "shadercache", "workshop"]

    def user(command):
        return machine.succeed(f"su ${username} -c '{command}'")

    def run():
        # Clears systemd's count of starts: it refuses a sixth in 10 seconds.
        machine.succeed("systemctl reset-failed separate-games")
        machine.succeed("systemctl start separate-games")

    def install_path():
        return machine.succeed(f"${pkgs.jq}/bin/jq -r .defaultSettings.defaultInstallPath {heroic}").strip()

    def check_moved():
        for folder in folders:
            target = machine.succeed(f"readlink {apps}/{folder}").strip()
            assert target == f"{library}/Steam/{folder}", target
        machine.succeed(f"cd {apps}/common && sha256sum -c {home}/sums")
        machine.succeed(f"test -x {apps}/common/Game/run")
        machine.succeed(f"test -z \"$(find {apps} -name '.*.separate-games')\"")

    machine.wait_for_unit("multi-user.target")
    machine.succeed(f"install -d -o ${username} -g users -m 700 {home}")

    with subtest("without Steam or Heroic, nothing is made"):
        run()
        machine.fail(f"test -e {home}/Games")

    with subtest("nothing moves while Steam is open"):
        user(f"mkdir -p {apps}/common/Game/data {apps}/compatdata/1/pfx {apps}/shadercache")
        user(f"head -c 5M /dev/urandom > {apps}/common/Game/data/big")
        user(f"echo small > {apps}/common/Game/run && chmod +x {apps}/common/Game/run")
        user(f"touch {apps}/common/Game/empty && ln -s run {apps}/common/Game/link")
        user(f"echo save > {apps}/compatdata/1/pfx/save")
        user(f"cd {apps}/common && sha256sum Game/data/big Game/run Game/empty > {home}/sums")
        machine.succeed("systemd-run --unit=fake-steam --uid=${username} ${steam}/bin/steam")
        machine.wait_until_succeeds("pgrep -x steam")
        run()
        machine.succeed(f"test -d {apps}/common && test ! -L {apps}/common")
        machine.succeed("systemctl stop fake-steam")

    with subtest("a copy cut short is thrown away, and made again"):
        user(f"mkdir -p {library}/Steam/common/Game && echo half > {library}/Steam/common/Game/run")
        # The library itself has to be a subvolume for the script to go on.
        user(f"mv {library} {home}/half")
        user(f"${pkgs.btrfs-progs}/bin/btrfs subvolume create {library}")
        user(f"mv {home}/half/Steam {library}/Steam && rmdir {home}/half")
        user(f"ln -s {library}/Steam/common {apps}/.common.separate-games")
        run()
        check_moved()

    with subtest("the old folder a cut-short run left is removed"):
        user(f"mkdir -p {apps}/.common.separate-games/Game")
        run()
        check_moved()

    with subtest("files in both places: neither is touched"):
        user(f"rm {apps}/temp && mkdir {apps}/temp && echo a > {apps}/temp/a && echo b > {library}/Steam/temp/b")
        run()
        machine.succeed(f"grep -qx a {apps}/temp/a && grep -qx b {library}/Steam/temp/b")
        user(f"rm -r {apps}/temp {library}/Steam/temp/b")
        run()
        check_moved()

    with subtest("a snapshot has the saves, and not the games"):
        # tmpfiles only makes it a subvolume where / is btrfs too, which a
        # machine's is and this VM's isn't.
        machine.succeed("rmdir /home/.snapshots && ${pkgs.btrfs-progs}/bin/btrfs subvolume create /home/.snapshots")
        machine.succeed("snapper -c home create")
        snapshot = machine.succeed("ls -d /home/.snapshots/*/snapshot | tail -1").strip()
        there = apps.replace("/home", snapshot, 1)
        machine.succeed(f"grep -qx save {there}/compatdata/1/pfx/save")
        machine.succeed(f"test -z \"$(find {snapshot} -name big)\"")
        machine.succeed(f"test -z \"$(ls -A {library.replace('/home', snapshot, 1)})\"")

    with subtest("Heroic's default folder is changed, and one picked by hand isn't"):
        user(f"mkdir -p {home}/.config/heroic")
        for before, after in [
            ("{}", f"{library}/Heroic"),
            (f'{{"defaultSettings":{{"defaultInstallPath":"{home}/Games/Heroic"}}}}', f"{library}/Heroic"),
            ('{"defaultSettings":{"defaultInstallPath":"/mnt/games"}}', "/mnt/games"),
        ]:
            machine.succeed(f"echo '{before}' > {heroic} && chown ${username} {heroic}")
            run()
            assert install_path() == after, install_path()
  '';
}
