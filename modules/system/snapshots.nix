{ config, pkgs, username, ... }:

# Hourly snapshots of /home on the disk itself (snapper), for getting back a
# file deleted or overwritten a few hours ago. See docs/snapshots.md.
#
# btrfs snapshots share every block with the live files, so one costs only
# what changed since: a snapshot is free until files change, and a deleted
# file keeps its space until the last snapshot holding it is gone. They
# live on the same disk, so they're no backup: the disk going takes them
# along.
#
# Games are left out. They're large and can be downloaded again, and one
# that was uninstalled would keep its space for a week. A snapshot stops at
# the edge of its subvolume, so they go in one of their own, ~/Games/Library
# (separateGames below). So are ~/.cache, which is rewritten all the time,
# and the Proton and Wine builds from outside Valve, which are replaced by
# new ones (separateCaches).
let
  home = config.users.users.${username}.home;

  # Makes each of these folders a subvolume, in the place it's in, with
  # everything that was there. Run as the user at every boot, before anyone
  # can log in: apps have files open in them from then on. Once they're
  # subvolumes it changes nothing.
  #
  # pnpm's store isn't one of them, large as it is: pnpm links the files of
  # a project to it, which can't be done from one subvolume to another.
  separateCaches = pkgs.writeShellApplication {
    name = "separate-caches";
    runtimeInputs = [ pkgs.btrfs-progs pkgs.coreutils ];
    text = ''
      [ -d "$HOME" ] && [ "$(stat -f -c %T "$HOME")" = btrfs ] || exit 0

      # A subvolume's top folder is always inode 256.
      is_subvolume() { [ "$(stat -c %i "$1")" = 256 ]; }
      # There from a user's first login to the last one's end.
      logged_in() { [ -e "/run/user/$(id -u)" ]; }

      # The copy shares its data with the original (--reflink), so it takes
      # no space and little time, and the two trade places in one step.
      # `swap` is the copy before that and the old folder after.
      separate() {
        local folder="$1" swap="$1.separate-caches"
        # A link is someone's own arrangement; nothing there, nothing to do.
        if [ -L "$folder" ] || [ ! -d "$folder" ]; then return 0; fi

        if is_subvolume "$folder"; then
          if [ -d "$swap" ]; then rm -rf "$swap"; fi
          return 0
        fi
        if logged_in; then
          echo "$folder is made a subvolume at the next boot."
          return 0
        fi

        # Stopped while copying: that copy may not be whole.
        if [ -d "$swap" ]; then rm -rf "$swap"; fi
        btrfs subvolume create "$swap"
        if ! cp -a --reflink=always "$folder/." "$swap/"; then
          echo "$folder couldn't be copied: left as it is." >&2
          rm -rf "$swap"
          return 0
        fi
        if logged_in; then
          echo "Someone logged in: $folder is made a subvolume at the next boot."
          rm -rf "$swap"
          return 0
        fi
        mv --exchange -T "$swap" "$folder"
        rm -rf "$swap"
        echo "$folder is a subvolume now."
      }

      separate "$HOME/.cache"
      # Where Heroic, and ProtonPlus for it and for Steam, put the builds.
      separate "$HOME/.config/heroic/tools"
      separate "$HOME/.local/share/Steam/compatibilitytools.d"
    '';
  };

  # Puts Steam's and Heroic's games in ~/Games/Library. Run as the user, at
  # every boot and deploy; once all is in place it changes nothing.
  #
  # Steam: the folders in steamapps with what it downloads or makes again
  # become links into the subvolume. Not compatdata, the Proton prefixes:
  # many games keep their saves there, and both the snapshots and the
  # backup (which stays in one subvolume too) would lose them. All of the
  # folders go in the same subvolume, because Steam moves a finished
  # download from one to another, and nothing can be renamed across two.
  #
  # Heroic: new games go in the subvolume, unless another folder was picked
  # in its settings. Ones already installed stay where they are, next to
  # Heroic's prefixes, until they're moved in Heroic (docs/snapshots.md).
  separateGames = pkgs.writeShellApplication {
    name = "separate-games";
    runtimeInputs = [ pkgs.btrfs-progs pkgs.coreutils pkgs.jq pkgs.procps ];
    text = ''
      library="$HOME/Games/Library"
      steamapps="$HOME/.local/share/Steam/steamapps"
      heroic="''${XDG_CONFIG_HOME:-$HOME/.config}/heroic/config.json"

      [ -d "$steamapps" ] || [ -s "$heroic" ] || exit 0
      [ "$(stat -f -c %T "$HOME")" = btrfs ] || exit 0

      # A subvolume's top folder is always inode 256.
      if [ ! -e "$library" ]; then
        mkdir -p "$HOME/Games"
        btrfs subvolume create "$library"
      elif [ "$(stat -c %i "$library")" != 256 ]; then
        echo "$library is there already and isn't a subvolume: games stay in the snapshots." >&2
        exit 0
      fi

      steam_runs() { pgrep -u "$(id -u)" -x steam > /dev/null; }

      # The copy shares its data with the original (--reflink), so it takes
      # no space and little time. Until it's whole, Steam's folder is the
      # real one; then the link and the folder trade places in one step.
      # `swap` is the link before that and the old folder after, which
      # tells where an interrupted run stopped.
      separate() {
        local from="$steamapps/$1" to="$library/Steam/$1" swap="$steamapps/.$1.separate-games"

        if [ -L "$from" ]; then
          if [ "$(readlink "$from")" = "$to" ]; then
            mkdir -p "$to"
            if [ -d "$swap" ] && [ ! -L "$swap" ]; then rm -rf "$swap"; fi
          fi
          return 0
        fi
        if steam_runs; then
          echo "Steam is open: $1 is moved at the next boot or deploy with it closed."
          return 0
        fi

        # Stopped while copying: that copy may not be whole.
        if [ -L "$swap" ]; then rm -rf "$to" "$swap"; fi

        if [ ! -e "$from" ]; then
          mkdir -p "$to"
          ln -s "$to" "$from"
          return 0
        fi
        if [ -d "$to" ] && ! rmdir "$to" 2> /dev/null; then
          echo "Both $from and $to have files: left as they are." >&2
          return 0
        fi

        mkdir -p "$library/Steam"
        ln -s "$to" "$swap"
        if ! cp -a --reflink=always "$from" "$to"; then
          echo "$from couldn't be copied: left as it is." >&2
          rm -rf "$to" "$swap"
          return 0
        fi
        # Opened in the meantime, it may have changed what was copied.
        if steam_runs; then
          echo "Steam was opened: $1 is moved at the next boot or deploy with it closed."
          rm -rf "$to" "$swap"
          return 0
        fi
        mv --exchange -T "$swap" "$from"
        rm -rf "$swap"
        echo "Moved $1 to $to."
      }

      if [ -d "$steamapps" ]; then
        for folder in common downloading temp shadercache workshop; do
          separate "$folder"
        done
      fi

      # Only where the setting is still Heroic's own default.
      if [ -s "$heroic" ] && jq -e --arg old "$HOME/Games/Heroic" \
           '.defaultSettings.defaultInstallPath // $old | . == $old' "$heroic" > /dev/null; then
        mkdir -p "$library/Heroic"
        jq --arg new "$library/Heroic" '.defaultSettings.defaultInstallPath = $new' \
          "$heroic" > "$heroic.separate-games"
        mv "$heroic.separate-games" "$heroic"
      fi
    '';
  };
in
{
  services.snapper.configs.home = {
    SUBVOLUME = "/home";

    # The user can list snapshots, compare them and undo changes
    # (`snapper -c home ...`) without sudo, and browse
    # /home/.snapshots/<n>/snapshot/ directly: SYNC_ACL gives the allowed
    # users read access to the root-owned .snapshots folder.
    ALLOW_USERS = [ username ];
    SYNC_ACL = true;

    # One an hour, kept for a day, plus one a day kept for a week. Kept
    # short on purpose: something big deleted from /home (a video, a VM
    # disk) only frees its space once the week is over, unless its
    # snapshots are deleted by hand (docs/snapshots.md says how). Older
    # history is a backup's job, where the config repo has one.
    TIMELINE_CREATE = true;
    TIMELINE_CLEANUP = true;
    TIMELINE_LIMIT_HOURLY = 24;
    TIMELINE_LIMIT_DAILY = 7;
    TIMELINE_LIMIT_WEEKLY = 0;
    TIMELINE_LIMIT_MONTHLY = 0;
    TIMELINE_LIMIT_QUARTERLY = 0;
    TIMELINE_LIMIT_YEARLY = 0;
  };

  # snapper keeps its snapshots in a .snapshots subvolume inside the one it
  # snapshots, and doesn't make it itself. "v" makes it a subvolume (not a
  # plain folder) on btrfs; on an installed machine it appears at the next
  # deploy. Being a subvolume of its own, it isn't inside the snapshots of
  # /home either, nor in /home/<user>, which is what a backup of the home
  # folder reads.
  systemd.tmpfiles.rules = [ "v /home/.snapshots 0750 root root -" ];

  # Not part of the login or of home-manager's activation, which has a time
  # limit: the first run copies every file's entry, which for a large
  # library can take minutes.
  systemd.services.separate-games = {
    description = "Keep games out of the snapshots of /home";
    wantedBy = [ "multi-user.target" ];
    unitConfig.RequiresMountsFor = home;
    serviceConfig = {
      Type = "oneshot";
      User = username;
      ExecStart = "${separateGames}/bin/separate-games";
    };
  };

  # Logins wait for it (systemd-user-sessions is what lets them in), and so
  # do the services that use the user's ~/.cache: home-manager's, and the
  # backup, which a missed night starts at boot. The limit is for a disk so
  # slow that it would keep someone out: what was cut short is thrown away
  # and tried again at the next boot.
  systemd.services.separate-caches = {
    description = "Keep caches and Proton builds out of the snapshots of /home";
    wantedBy = [ "multi-user.target" ];
    before = [ "systemd-user-sessions.service" "home-manager-${username}.service" "backup.service" ];
    unitConfig.RequiresMountsFor = home;
    serviceConfig = {
      Type = "oneshot";
      User = username;
      ExecStart = "${separateCaches}/bin/separate-caches";
      TimeoutStartSec = "3min";
    };
  };
}
