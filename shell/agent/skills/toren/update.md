# Updating Toren

`toren update` brings the machine to the newest Toren. "The newest" means the
newest commit on the machine's channel **that passed CI**, not simply the
newest commit. The channel is `stable` (the `main` branch, where releases are
cut) unless the user chose `unstable` (`dev-unstable`, where every change
arrives first).

## Commands

```sh
toren update --check        # report only: "up to date" or "update available: old -> new"
toren update                # Toren (no root needed; sudo is asked for when it installs)
sudo toren update           # also the Void system packages (XBPS), with a Btrfs snapshot
sudo toren update --unstable # this once, from dev-unstable
toren update --wait         # wait for CI still running on the newest commit
toren update --force        # take the newest commit without checking CI (risky)
toren version --commit      # the commit this machine runs
```

`--check` exits 0 when up to date and 3 when an update is available.

## What an update does, in order

1. **System packages** (only `sudo toren update` or `--system`): `xbps-install
-Su`. When a third-party repository lags a library change ("broken,
   unresolvable shlib"), the affected packages are held for that run and
   released afterwards; everything else updates.
2. **Toren**: fetch the channel's branch (30 s limit; offline it uses the last
   fetch), choose the newest commit whose GitHub checks all passed, and apply
   it with `installation/apply-repo.sh` (files, Go tools, new packages). A
   file Toren no longer ships is removed from `/usr/share/toren/shell` and
   `shell-desktop`, so nothing stale keeps loading. A commit older than the one
   applied is never applied. What changed is listed. Then the one-time fixes
   (`toren migrate`): system ones as root, then the user's; each runs once.
3. **Flatpaks**.
4. **Refresh**: the running desktop picks up the change without a logout
   (`toren refresh`: user services re-synced, Hyprland reloaded, the shell and
   Toren's daemons restarted).

## Reading the output

- "checks for the newest commit X are still running; taking the last commit
  that passed, Y" — normal; run again later or `--wait`.
- "the newest commit X failed CI" — the branch is broken upstream; the machine
  stays on the last good commit. `--force` would install the broken one.
- "could not read CI results from GitHub" — offline or rate-limited; nothing is
  applied. `GITHUB_TOKEN` raises the rate limit.
- "the installed Toren (X) is newer than Y" — nothing to do. Seen after
  `--unstable` on a machine that follows stable.
- "the installed Toren (X) has changes that main does not have yet" — the same,
  after `main` got a fix of its own. Nothing was applied. Follow the test version
  with `sudo toren channel set unstable`, or go back with `--force`.
- "Could not resolve host" — no internet, often right after starting up. Check
  the connection and run it again.

## Channels, firmware, cleanup

- `toren channel get`; `sudo toren channel set stable` follows releases
  (`main`, the default), `unstable` follows `dev-unstable`. Both only take
  commits that passed CI.
- `toren firmware` lists firmware updates (fwupd); `toren firmware update`
  installs them.
- `toren clean` removes orphaned packages and the package cache (XBPS asks
  first).
- A desktop notice says when an update is available or a reboot would finish
  one (the `toren-updates` user service runs `toren notify-updates`).

## Repairing without updating

`toren reinstall` applies the files of the commit already installed again:
for shipped files that were deleted or edited by hand.

## Going back

To undo a whole update, packages included, go back to its snapshot: `toren
snapshot` lists them, `sudo toren rollback --system NAME` picks one, then restart.
Plain `toren rollback` brings back only the desktop's configuration.

- `toren rollback` — the previous config revision (Toren keeps the three newest
  in `~/.local/state/toren/revisions/`).
- `toren snapshot` — list system snapshots: when, why (before an update, before
  installing packages, by hand) and which Toren each holds.
  `toren snapshot create` takes one by hand.
- `sudo toren rollback --system <snapshot>` — make a pre-update Btrfs snapshot
  the root at the next reboot (`toren rollback --system` lists them; the five
  newest pre-update snapshots are kept). The old root is kept until deleted.

## Downloads are slow

`toren mirror fastest` times the Void mirrors and uses the quickest;
`toren mirror list` shows them, `toren mirror set NAME` picks one,
`toren mirror reset` goes back to the default. Updates keep the choice.
