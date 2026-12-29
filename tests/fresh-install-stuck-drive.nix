{ pkgs, freshInstall }:

# A drive that doesn't answer, in the PC the installer is started on: it
# searches every drive for a config repo, and one that hung on a file held
# the install window at "Looking at this computer..." for good. A process
# waiting for such a disk can't be killed, so that takes a real one, in a
# VM: a disk whose reads the device mapper holds back, all of them, or
# only those of one file on it.
#
#   nix build .#checks.x86_64-linux.fresh-install-stuck-drive -L
#
# `fresh-install --describe` (what the window runs) has to end in time,
# leave that drive out, say so, mark its disk, and still find what's on
# the one next to it.
pkgs.testers.runNixOSTest {
  name = "fresh-install-stuck-drive";

  nodes.machine = { pkgs, ... }: {
    virtualisation.memorySize = 3072;
    virtualisation.cores = 2;
    virtualisation.emptyDiskImages = [ 256 256 ];
    nix.settings.experimental-features = [ "nix-command" "flakes" ];
    environment.systemPackages = [ freshInstall pkgs.jq pkgs.git pkgs.age pkgs.lvm2 pkgs.smartmontools pkgs.e2fsprogs ];
  };

  testScript = ''
    import json

    machine.wait_for_unit("multi-user.target")
    # The good disk: someone's tokens on it.
    machine.succeed(
        "mkfs.ext4 -q -L GOOD /dev/vdc && mkdir /good && mount /dev/vdc /good && mkdir /good/personal-secrets"
        " && echo A_TOKEN=x >/good/personal-secrets/env && umount /good"
    )
    # The other: its filesystem is on a layer that can be told to hold
    # everything back.
    machine.succeed(
        "echo 0 $(($(blockdev --getsz /dev/vdb) - 2048)) linear /dev/vdb 2048 | dmsetup create bad",
        "mkfs.ext4 -q -L BAD /dev/mapper/bad && mkdir /bad && mount /dev/mapper/bad /bad"
        " && head -c 20000 /dev/urandom | base64 >/bad/key.txt && umount /bad && udevadm settle",
        "echo 3 >/proc/sys/vm/drop_caches",
    )

    def describe() -> dict:
        # Through a pipe, as the window reads it: it ends when nothing
        # has it open any more.
        out = machine.succeed("SCAN_LIMIT=12 timeout 150 fresh-install --describe 2>/tmp/said | cat", timeout=170)
        print(machine.succeed("cat /tmp/said"))
        return json.loads(out)

    def health(found: dict) -> dict:
        return {disk["device"]: disk["health"] for disk in found["disks"]}

    with subtest("both answering"):
        found = describe()
        assert health(found)["/dev/vdb"] != "no answer", health(found)
        assert found["tokens"] == "env", found["tokens"]

    def left_out() -> None:
        machine.succeed("echo 3 >/proc/sys/vm/drop_caches")
        found = describe()
        machine.succeed("grep -q 'BAD.*answer.*/dev/vdb may be failing' /tmp/said")
        # Something does wait for it, and can't be ended.
        machine.succeed("ps -eo stat,args | grep '^D' | grep -v grep")
        assert health(found)["/dev/vdb"] == "no answer", health(found)
        assert health(found)["/dev/vdc"] != "no answer", health(found)
        assert found["tokens"] == "env", found["tokens"]

    with subtest("one that doesn't answer when it's mounted"):
        machine.succeed("dmsetup suspend --nolockfs bad")
        left_out()
        machine.succeed("dmsetup resume bad")
        machine.wait_until_succeeds("dmsetup info -c --noheadings -o open bad | grep -qw 0", timeout=60)

    with subtest("one that doesn't answer for a file on it"):
        # Where the file is, in 4 KiB blocks: from there on, every read
        # takes an hour.
        first, count = machine.succeed(
            "mount -o ro /dev/mapper/bad /bad; filefrag -b4096 -v /bad/key.txt | awk '$1 == \"0:\" { print $4 + 0, $6 + 0 }'; umount /bad"
        ).split()
        start, length = int(first) * 8, int(count) * 8
        end = start + length
        size = int(machine.succeed("blockdev --getsz /dev/mapper/bad"))
        table = "\\n".join([
            f"0 {start} linear /dev/vdb 2048",
            f"{start} {length} delay /dev/vdb {2048 + start} 3600000",
            f"{end} {size - end} linear /dev/vdb {2048 + end}",
        ])
        machine.succeed(f"modprobe dm-delay; dmsetup suspend bad && printf '{table}\\n' | dmsetup load bad && dmsetup resume bad")
        left_out()

    # Off at the plug: shutting down would wait for that read too.
    machine.crash()
  '';
}
