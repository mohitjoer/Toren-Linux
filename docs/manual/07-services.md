# Services, firmware and downloads

## Optional services

Switchable with one command each (a fresh install already enables Bluetooth
and printing):

```sh
toren enable --list        # each one, on or off
toren enable docker        # also: bluetooth, fingerprint, libvirt, printing, ssh, tailscale
toren disable docker
```

Enabling installs what is missing, starts the service now and at every boot,
and adds you to its group where it has one (log out and in once for that).
Disabling stops it and keeps the package installed.
`toren enable fingerprint` needs a supported fingerprint reader; enrol
afterwards with `toren fingerprint enroll`.

## Tailscale file sharing

When Tailscale is enabled (`toren enable tailscale`), share files directly across your devices:

```sh
toren share devices                # list available Tailscale devices
toren share send file.tar.gz phone # send a file via Taildrop
toren share receive                # fetch incoming files into ~/Downloads
```

`toren share receive` shows a desktop notification when it fetches files.

## User extension hooks

You can run custom scripts when Toren lifecycle events occur by placing executable scripts in:

```sh
~/.config/toren/hooks/<event>/
```

Supported events:

- `pre-update`: runs before `toren update` starts
- `post-update`: runs after `toren update` finishes successfully
- `post-theme`: runs after `toren theme set` applies a look
- `post-login`: runs when logging in to the graphical desktop session

Hooks run in alphabetical order as your user with a 30s timeout, logged to `~/.local/state/toren/hooks.log`.
A failing hook is reported but never aborts Toren's own operations.
Environment variables passed: `ASURA_EVENT`, `ASURA_HOOK_DIR`, `ASURA_USER`.

## The firewall

Incoming connections are blocked; everything you start (browsing, updates)
works. Services you enable that listen for connections (SSH, for example) may
need a rule in `/etc/nftables.conf`.

## Firmware

```sh
toren firmware          # check for device firmware updates
toren firmware update   # install them; some apply at the next reboot
```

## Faster downloads

```sh
toren mirror fastest       # time the mirrors and use the quickest
toren mirror list
toren mirror reset
```
