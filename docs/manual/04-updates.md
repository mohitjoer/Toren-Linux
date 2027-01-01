# Updates and going back

```sh
toren update            # Toren and the desktop
sudo toren update       # also every system package, with a snapshot first
toren update --check    # is there anything new?
```

Toren only installs versions that passed its automatic tests, so an update
that is still being tested is not offered yet. The desktop picks up an update
without logging out. A notice appears when an update is available, and when a
reboot would finish one (a new kernel).

While it runs, one line per step shows what is happening. Everything the
programs print goes to `~/.cache/toren/update.log`, and a step that fails shows
the end of it. `TOREN_UPDATE_PLAIN=1 toren update` prints it all on the screen
instead.

Toren Files, Viewer, Connect, Assistant and `tpm` are updated too, also when
there is no new Toren.

## Channels

```sh
toren channel get
sudo toren channel set stable     # releases (main, the default)
sudo toren channel set unstable   # every change as soon as it passes (dev-unstable)
```

## Firmware

`toren firmware` lists firmware updates for your laptop, SSD and devices;
`toren firmware update` installs them.

## Holding packages back, and cleaning up

```sh
toren hold                 # list the packages held back from updates
toren hold <package>...    # hold packages so system updates skip them
toren unhold <package>...  # release held packages again
toren clean                # remove orphaned packages and the package cache
```

`toren clean` removes packages nothing needs any more and the downloaded
package files. XBPS lists what it will remove and asks before it does;
kernels are left alone.

## Disk warnings

A notice appears when the disk is almost full, and when a disk reports that it
is failing or wearing out (checked once a day). **Settings > System > Storage**
shows what takes the space and cleans some of it up.

## Going back

If Toren does not start, or starts broken: choose **Toren Linux snapshots** in
the boot menu, then the day you want. (No menu? Press Esc right after the
computer's own logo.) The system runs as it was, with your
current files. Nothing you change in the system there is kept after a restart,
so you can look around first; `sudo toren rollback --system NAME` makes that
snapshot your system for good. A new snapshot is in the menu within a few
minutes.

When Toren does not come up three times in a row, it does this by itself: it
starts the newest snapshot, or an older one if that fails too, and tells you.
**Keep this system** in that message makes it your system for good. Otherwise
the next restart tries the newer system again.

- `toren rollback`: your desktop settings as they were before the last change.
- `toren snapshot`: the system snapshots, with the date, why each was taken
  (before an update, before installing or removing packages, by hand) and
  which Toren it holds.
- `sudo toren rollback --system NAME`: boot the system as it was in that
  snapshot (from the next restart). Your files in /home are not touched.
  The kernel goes back too, except on an encrypted install: there a snapshot
  that does not fit the installed kernel is refused unless `--force` is given.
- `sudo toren snapshot create`: take one by hand before you try something.

## A fresh system with the same files

Start the computer from a Toren USB stick and choose **Reinstall Toren, keep my
files** in the installer. It is offered when Toren is already on the computer,
with the Btrfs filesystem.

- Stays: everything in /home, the accounts and their passwords, Wi-Fi networks,
  Bluetooth devices, language, time zone and the computer's name.
- Your apps: Flatpak apps come along. The others are downloaded again after the
  first start, once the computer is online; you can leave some out, and a
  notice names any that could not be found.
- Replaced: the system itself. Databases, Docker containers and anything put
  into system folders by hand are not carried over.
- Windows and other systems on the drive are not touched, and stay in the boot
  menu.

The new system is built beside the old one and takes its place at the end, so it
needs about 10 GB free. If something goes wrong, the old system is put back.
Afterwards it is kept for 30 days as `@before-reinstall-` and the date, and
then removed by itself. Your files are not copied anywhere else: a backup of the
important ones is still wise.
