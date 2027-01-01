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
Environment variables passed: `TOREN_EVENT`, `TOREN_HOOK_DIR`, `TOREN_USER`.

## The firewall

Incoming connections are blocked; everything you start (browsing, updates)
works. To let something in, such as file sharing, LocalSend, SSH or a game
server, switch it on in Settings > Network & devices > Firewall, or:

```sh
toren firewall                            # what is allowed
sudo toren firewall allow localsend
sudo toren firewall allow 8080/tcp --name "Test site"
sudo toren firewall block 8080/tcp
```

Only your own network can connect, unless you add `--anywhere`.

## Printers

Settings > Network & devices > Printers finds and adds printers, prints a test page and removes
them. Turn on *Find printers on your network* there first, or plug the printer
in by USB. Most printers made since 2015 need no driver; *Drivers for older
printers* on the same page installs the rest.

```sh
sudo toren printer discovery on
sudo toren printer scan
sudo toren printer add 192.168.1.50 --name Office
```

## People

Settings > Lock & login > Users adds someone to this computer, and changes names, pictures,
passwords and who is an administrator. In a terminal, `toren user --help`.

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
