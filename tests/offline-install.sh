#!/usr/bin/env bash
# Checks that the live stick (installer/live.nix) holds everything an
# install needs, so that it works with no network: for each machine in
# hosts/, a machine nobody has seen (another name, user, keyboard, disk
# and hardware scan), in a config repo of its own, as fresh-install.sh
# starts one: the template, with the OS as its input through the lock the
# installer writes. And for that machine the two things an install builds:
# its core system and the script that partitions its disk.
# tests/offline-install.py then follows both down to what the ISO holds.
#
# That config repo also has an input of its own, which nothing can fetch,
# and modules that import from it: what a real one may have, and what
# the stick can't hold. None of a config repo's own modules is part of the
# core, not even the two named like core modules (system/base.nix,
# home/apps/zen.nix), so neither of the two may need the input, and the
# lock the installer writes has to keep it as the config locked it
# (fresh-install.sh's build_lock) for Nix not to go looking for it.
#
# The hardware scan is as nixos-generate-config writes one, with the import
# it always starts with: that turns the redistributable firmware on, and
# with it the CPU's microcode, which each machine's initrd is built with.
#
# Each machine names a wallpaper of its own to start on, as a config repo
# with wallpapers does: whatever a machine's variables are built into has
# to build from what the stick holds.
#
# And each machine comes twice: once as hosts/ has it, and once with the
# installer's low-end choice the other way (lowMemory, which whoever
# installs is asked about whatever the machine it's copied from says):
# the low-end desktop and the laptop that isn't one are machines no
# example is.
#
# What it catches: a package the install would have to download because
# the ISO only held what the OS's own machines use (the partitioning
# script wanted ZFS's tools, which a live session without ZFS didn't
# have), or a build tool missing for one of the small derivations that
# differ from machine to machine, or the CPU's microcode (the stand-in
# scans here once left out what switches it on, and no real machine could
# be installed without a network), or the driver of a part the scan found
# (Intel's NPU: such a machine set out to build a toolchain from source),
# or a script that a variable is written
# into and that is checked as it's built (the wallpaper's name was, in a
# script the linter then had to be there for).
#
# And that the stick holds no more than that: over a limit, it lists the
# largest things in it. An app of some size put among the core's packages
# (modules/home/default.nix once had Bottles and an Electron app) is
# easily missed, since everything still works. Nor any package that only
# comes after the first login, with the modules outside the core: one of
# those may be there because something in the core is built on it, never
# for itself.
#
# It builds what the ISO holds (not the ISO itself), so it takes as long
# as that does the first time: .github/workflows/release-iso.yml runs it
# before publishing. Here:
#
#   bash tests/offline-install.sh
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
nix=(nix --extra-experimental-features "nix-command flakes")

# The OS as git has it, uncommitted changes included: what the ISO is
# built from. And the made-up machines' config repo, next to it.
mkdir "$work/repo" "$work/strangers"
git -C "$repo" ls-files -z | tar -C "$repo" --null -T - -cf - | tar -C "$work/repo" -xf -
cp -r "$work/repo/templates/config/." "$work/strangers/"
mkdir "$work/strangers/hosts"
"${nix[@]}" eval --raw "path:$work/repo#lib.configLock" >"$work/os.lock"

sed -i 's|^  inputs.succubi-os.url = .*|&\n  inputs.elsewhere.url = "github:nobody/nothing";|' "$work/strangers/flake.nix"
grep -q 'inputs.elsewhere.url' "$work/strangers/flake.nix" || { echo "!! The config template's flake.nix has no succubi-os input line to add one after." >&2; exit 1; }
mkdir -p "$work/strangers/modules/system" "$work/strangers/modules/home/apps"
echo '{ imports = [ ./elsewhere.nix ./system/base.nix ]; }' >"$work/strangers/modules/default.nix"
echo '{ configInputs, ... }: { imports = [ configInputs.elsewhere.nixosModules.default ]; }' >"$work/strangers/modules/elsewhere.nix"
cp "$work/strangers/modules/elsewhere.nix" "$work/strangers/modules/system/base.nix"
echo '{ imports = [ ./apps/zen.nix ]; }' >"$work/strangers/modules/home/default.nix"
echo '{ configInputs, ... }: { imports = [ configInputs.elsewhere.homeModules.default ]; }' >"$work/strangers/modules/home/apps/zen.nix"
cat >"$work/own.lock" <<'JSON'
{
  "nodes": {
    "elsewhere": {
      "locked": { "lastModified": 1, "narHash": "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=", "owner": "nobody", "repo": "nothing", "rev": "0000000000000000000000000000000000000000", "type": "github" },
      "original": { "owner": "nobody", "repo": "nothing", "type": "github" }
    },
    "root": { "inputs": { "elsewhere": "elsewhere", "succubi-os": "succubi-os" } },
    "succubi-os": { "original": { "owner": "hellenast", "repo": "succubi-os", "type": "github" } }
  },
  "root": "root",
  "version": 7
}
JSON
# (The OS as the template's flake.nix asks for it: its branch, if any.)
jq --slurpfile os "$work/os.lock" '.nodes["succubi-os"].original = $os[0].nodes["succubi-os"].original' "$work/own.lock" >"$work/own.lock.new"
mv "$work/own.lock.new" "$work/own.lock"
# The installer's own way of putting the two locks together.
# shellcheck source=/dev/null
source <(sed -n '/^own_inputs_locked() {$/,/^}$/p' "$repo/fresh-install.sh")
declare -F own_inputs_locked >/dev/null || { echo "!! fresh-install.sh has no own_inputs_locked to take." >&2; exit 1; }
own_inputs_locked "$work/os.lock" "$work/own.lock" >"$work/strangers/flake.lock"

strangers=()
# make_stranger HOST as-it-is|the-other-way: someone else's machine that
# started as HOST, low-end as HOST is or the other way.
make_stranger() {
    local host=$1 lowend=$2 stranger=stranger-$1 was now
    [[ $lowend == as-it-is ]] || stranger+=-low-end-$lowend
    mkdir "$work/strangers/hosts/$stranger"
    # What an install changes: the disk and the keyboard here, who it's
    # for in user.json, and the hardware scan. And one thing a config
    # repo may: the wallpaper its machines start on.
    sed -E -e 's|^( *disk = ).*|\1"/dev/disk/by-id/virtio-SOMEONE-ELSES";|' \
        -e 's|^( *consoleKeyMap = ).*|\1"de";|' -e 's|^( *keyboardLayout = ).*|\1"de";|' \
        -e 's|^( *keyboardVariant = ).*|\1"nodeadkeys";|' -e 's|^( *keyboardModel = ).*|\1"pc105";|' \
        -e '0,/^\{$/s|^\{$|{\n  defaultWallpaper = "theirs.jpg";|' \
        "$repo/hosts/$host/variables.nix" >"$work/strangers/hosts/$stranger/variables.nix"
    grep -q 'defaultWallpaper = "theirs.jpg";' "$work/strangers/hosts/$stranger/variables.nix" || { echo "!! $host's variables.nix has no opening line to name a wallpaper after." >&2; exit 1; }
    if [[ $lowend == the-other-way ]]; then
        was=$(sed -nE 's#^ *lowMemory = (true|false);$#\1#p' "$repo/hosts/$host/variables.nix")
        case $was in
            true) now=false ;;
            false) now=true ;;
            *)
                echo "!! $host's variables.nix has no lowMemory line to turn the other way." >&2
                exit 1
                ;;
        esac
        sed -i -E "s#^( *lowMemory = )$was;#\\1$now;#" "$work/strangers/hosts/$stranger/variables.nix"
    fi
    cat >"$work/strangers/hosts/$stranger/user.json" <<'JSON'
{ "username": "someone", "userDescription": "Someone Else", "timeZone": "Europe/Lisbon", "defaultLocale": "pt_PT.UTF-8" }
JSON
    cat >"$work/strangers/hosts/$stranger/hardware-configuration.nix" <<'NIX'
{ config, lib, modulesPath, ... }:
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") (modulesPath + "/profiles/qemu-guest.nix") ];
  boot.initrd.availableKernelModules = [ "ata_piix" "virtio_pci" "xhci_pci" "usbhid" "usb_storage" "sd_mod" "virtio_blk" "sdhci_pci" ];
  boot.kernelModules = [ "kvm-amd" ];
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  # A real scan has its CPU maker's line; here both, so that the stick is
  # asked for either's.
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
  # What a real scan adds for hardware that wants a package of its own,
  # which the stick doesn't hold: the core has to leave it for the first
  # deploy (installer/core-hardware.nix).
  hardware.cpu.intel.npu.enable = true;
  virtualisation.virtualbox.guest.enable = true;
  virtualisation.hypervGuest.enable = true;
}
NIX
    strangers+=("$stranger")
}
for host in "$repo"/hosts/*/; do
    host=$(basename "$host")
    [[ -f $repo/hosts/$host/variables.nix && -f $repo/hosts/$host/hardware-configuration.nix ]] || continue
    make_stranger "$host" as-it-is
    make_stranger "$host" the-other-way
done
((${#strangers[@]})) || { echo "!! No machine in hosts/ to start from." >&2; exit 1; }

echo "==> Building what the live ISO holds"
# shellcheck disable=SC2016 # Nix's ${...}, not the shell's
held=$("${nix[@]}" build --impure --no-link --print-out-paths --expr '
  let
    live = (builtins.getFlake "path:'"$work/repo"'").legacyPackages.x86_64-linux.installerSystems.live;
  in live.pkgs.closureInfo {
    rootPaths = live.config.isoImage.storeContents ++ [ live.config.system.build.toplevel ];
  }')
echo "    $(wc -l <"$held/store-paths") store paths."

# Before compression, which makes about a third of it. It was 8.4 GiB when
# this was written: raise the limit if what grew belongs on the stick.
limit_gib=9
sizes=$(xargs "${nix[@]}" path-info --size <"$held/store-paths" | sort -k2 -nr)
total_mib=$(awk '{ sum += $2 } END { printf "%d", sum / 1048576 }' <<<"$sizes")
echo "    $total_mib MiB in all, before compression."
if ((total_mib > limit_gib * 1024)); then
    echo "!! That's over $limit_gib GiB. The largest of it, in MiB:" >&2
    awk 'NR <= 25 { printf "    %5d  %s\n", $2 / 1048576, substr($1, 45) }' <<<"$sizes" >&2
    echo "!! What isn't needed before the first login belongs in a module outside the core (installer/core-modules.nix)." >&2
    exit 1
fi

# What the machine with every module installs, against what's held. (The
# live system counts for nothing as what needs a package: it's where one
# listed for the stick by hand would show up.)
echo "==> Packages that come after the first login"
# shellcheck disable=SC2016 # Nix's ${...}, not the shell's
installed=$("${nix[@]}" eval --impure --raw --expr '
  let
    machine = (builtins.getFlake "path:'"$work/repo"'").nixosConfigurations.example-everything;
    inherit (machine) config;
    inherit (machine.pkgs) lib;
    home = builtins.head (builtins.attrValues config.home-manager.users);
    paths = package: map (output: builtins.unsafeDiscardStringContext "${package.${output}}") (package.meta.outputsToInstall or [ "out" ]);
  in lib.concatLines (lib.unique (lib.concatMap paths
    (builtins.filter lib.isDerivation (config.environment.systemPackages ++ home.home.packages))))')
if (($(wc -l <<<"$installed") < 200)); then
    echo "!! Only $(wc -l <<<"$installed") packages in the machine with every module: this check has nothing to go by." >&2
    exit 1
fi
strays=0
while read -r package; do
    # Held, and of any size: under a MiB are the markers and small scripts
    # that an install puts together itself.
    awk -v package="$package" '$1 == package && $2 >= 1048576 { found = 1 } END { exit !found }' <<<"$sizes" || continue
    # (Not one pipe into grep -q: it stops reading at the first match, and
    # what writes to it dies of that, which pipefail takes for a failure.)
    needed_by=$(nix-store --query --referrers "$package" | grep -vxF "$package" | grep -v -- '-nixos-system-succubios-live-' || true)
    grep -qxFf "$held/store-paths" <<<"$needed_by" && continue
    echo "!! ${package#*-} is on the stick, and nothing in the core needs it." >&2
    strays=$((strays + 1))
done <<<"$installed"
((strays == 0)) || exit 1
echo "    None of them is there for itself."

# The OS itself is an input of the config: an install evaluates from the
# copy on the stick, which has to be there.
os=$(sed -n 's|.*"path": *"\(/nix/store/[^"]*\)".*|\1|p' "$work/strangers/flake.lock" | head -n 1)
if [[ -z $os ]] || ! grep -qxF "$os" "$held/store-paths"; then
    echo "!! The live ISO doesn't hold the OS's own source (${os:-no path in the lock}): no config could be evaluated offline." >&2
    exit 1
fi

failed=0
for stranger in "${strangers[@]}"; do
    echo "==> ${stranger#stranger-}, as someone else's machine"
    core=$("${nix[@]}" eval --raw "path:$work/strangers#coreSystems.\"$stranger\".drvPath")
    disk=$("${nix[@]}" eval --raw "path:$work/strangers#coreDiskSetup.\"$stranger\".drvPath")
    python3 "$repo/tests/offline-install.py" "$held/store-paths" "$core" "$disk" | sed 's/^/    /' || failed=1
    # Left out of the core, the config repo's own modules have to be on
    # the core's list of what the first deploy brings (first-boot.nix's
    # /etc/succubios/setup-pending), the two named like core modules too:
    # left out and not listed, they would never arrive.
    pending=$(nix-store --query --requisites "$core" | grep -- '-etc-succubios-setup-pending\.drv$' | head -n 1 || true)
    for module in elsewhere.nix system/base.nix home/apps/zen.nix; do
        if [[ -z $pending ]] || ! grep -qF "$module" "$pending"; then
            echo "    !! the core doesn't list the config's own $module for the first deploy"
            failed=1
        fi
    done
done
if ((failed)); then
    echo "!! An install from the live stick would need the network for the above (installer/default.nix decides what the stick holds), or would leave a module behind." >&2
    exit 1
fi
echo "Every one of them installs from the stick alone."
