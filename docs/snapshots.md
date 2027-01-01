# Snapshots and the health icon

Two things watch over what's on the disk: hourly snapshots of `/home`, for getting back a file that was deleted or overwritten, and the health icon in the bar, which says when the disk itself or the snapshots need a look.

Neither is a backup. The snapshots are on the same disk as the files, so a lost or broken disk takes both. SuccubiOS doesn't copy anything off the machine by itself: that's for a config repo to add, with whatever storage its owner has ([getting-started.md](getting-started.md#modules-secrets-and-inputs-of-your-own)).

## The last few days

`/home` has a snapshot on the disk itself every hour (`modules/system/snapshots.nix`, snapper): the last 24 hours hour by hour, and one a day for the week before. They're instant to get files from and need no network.

```
snapper -c home list                                    # the snapshots, numbered, with their dates
ls /home/.snapshots/42/snapshot/maria/Documents         # browse one: read-only, as it was then
cp -a /home/.snapshots/42/snapshot/maria/notes.txt ~/notes.restored.txt
snapper -c home status 42..0                            # what changed since snapshot 42 (0 is now)
snapper -c home undochange 42..0 /home/maria/notes.txt  # put that file back as it was in 42
```

No sudo needed for any of these. `undochange` overwrites the current file, so copying it out first is the safer habit.

Space: a snapshot only costs what changed after it, but something deleted keeps its space until the last snapshot holding it expires, up to a week. To free it now (after deleting a large video, say), delete the snapshots: `sudo snapper -c home delete 30-45` (numbers from `snapper -c home list`).

### Games and caches are left out

Steam's and Heroic's games go in `~/Games/Library`, a btrfs subvolume of its own, which the snapshots of `/home` don't include: uninstalling a game frees its space right away. A game's own folder can't be brought back from a snapshot, then, nor can mods or saves kept in it. The Proton and Wine prefixes, where most Windows games keep their saves, are still in the snapshots.

- **Steam**: `common`, `downloading`, `temp`, `shadercache` and `workshop` in `~/.local/share/Steam/steamapps` are links into the library. Games already installed are moved at a boot or deploy with Steam closed, with nothing to download again. To do it at once, close Steam and run `sudo systemctl start separate-games`; `journalctl -u separate-games` says what was moved. Steam libraries added in other folders of `/home` stay in the snapshots.
- **Heroic**: new games go in `~/Games/Library/Heroic`, unless another folder was picked in its settings. Ones installed before stay in `~/Games/Heroic`, and in the snapshots, until they're moved there from the game's page in Heroic.

Two more kinds of folder are left out, each made a subvolume where it is, with what was in it, at the first boot after the deploy (before the login, which that one time can take a little longer):

- **`~/.cache`**, which apps rewrite all the time.
- **Proton and Wine builds** from outside Valve: `~/.config/heroic/tools` and `~/.local/share/Steam/compatibilitytools.d`, where Heroic and ProtonPlus put them.

`journalctl -u separate-caches` says what was done. `Downloads` and the trash stay in the snapshots: they're the only way back to what's deleted there, since a backup usually leaves those out.

Snapshots from before the move still hold what they had, until they expire or are deleted.

## The bar's health icon

The shield in the bar, just above the deploy icon, sums up the state of what's stored here: the hourly snapshots, each drive's own health report and btrfs's error counters. On a laptop it also shows the battery's health: how much a full charge holds now, as a percentage of what it held new. It's dimmed when all of it is fine, in full colour when something is worth a look, and red when something needs doing. Hovering it lists each check and what it found, with a **Check now** button (no password; it only does what its timer already does).

It turns red when:

- the last snapshot of `/home` is more than two hours old (once the machine has been up that long)
- a drive says it's failing, or an NVMe drive raises a critical warning
- btrfs has counted read, write or checksum errors, or the last scrub found some

It's in full colour, but not red, for a drive past 90% of its rated wear or a battery down to less than 60% of its original capacity.

The checks run every half hour and two minutes after boot (`system-health` in `modules/system/disk-health.nix`, which writes `/run/system-health/status.json`). `sudo system-health` runs them by hand.

### More checks, and a backup

A config repo's module can add checks of its own to the icon with `succubios.health.checks`: a list of programs, each printing a line for each thing it checked, as a name, a level (`ok`, `warn`, `error`, or `off` for "not set up here") and what to say, separated by tabs.

A backup fits in the same way. Where the machine has a service named `backup.service`, the icon shows a cloud while it runs and the popout gets a **Back up now** button that starts it, and the check named `Backup` is the one that says how the last run went. The checks run again when that service asks for it (`systemctl start system-health.service` before and after its run).
