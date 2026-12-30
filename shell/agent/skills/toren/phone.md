# Connecting a phone (Toren Connect)

Toren Connect links an Android phone or an iPhone with this computer, over Wi-Fi
on the same network or over Bluetooth. It is off until the user turns it on.

## Connecting

1. Settings, **Phone**: turn on **Connect to phones**.
2. Show the code and scan it with the phone's camera. For Android the page that
   opens has the app. That app is made by this computer, for this computer only.
3. Install it on your own network only: whoever has that app file can ask to connect.

Turning the switch off, or forgetting the phone, makes that app stop working; a
new code makes a new app.

## What it does

- Phone battery, notifications (with replies) and calls on the computer.
- Files, links and text in both directions; the clipboard if the user allows it.
- Music and volume of the computer from the phone; slideshow next and previous.
- The device as a second screen, over Wi-Fi or a USB cable with tethering: "Use as second screen" in the app. Touching it needs its own permission. Needs `wf-recorder`.
- Find my phone, and find my laptop: each makes the other ring.

It does not browse the phone's files, use the phone as a mouse or keyboard, or let
the phone run commands.

## When it does not work

- **Not found, or it times out:** both must be on the same Wi-Fi. Guest networks
  often keep devices apart. If Settings, Phone says the firewall keeps phones
  out, allow them there (`sudo toren firewall allow kdeconnect` does the same).
- **"App was denied access" when allowing notifications on Android:** open the
  phone's Settings, Apps, Toren Connect, the menu with three dots, **Allow
  restricted settings**, then allow notifications again.
- **Is the service running:** `sv status ~/.config/service/toren-connect`; its log
  is `~/.local/state/toren/toren-connect.log`.

## Commands

```sh
toren-connect list                # the phones and their battery
toren-connect app                 # make an app for a phone, and show its code
toren-connect qr                  # pair an iPhone
toren-connect send FILE           # or a link
toren-connect text "TEXT"         # onto the phone's clipboard
toren-connect ring                # find the phone
toren-connect unpair              # forget it
toren-connect allow notifications|clipboard|media|calls|slides|screen|touch on|off
```

Accepting a phone (`toren-connect pair`), ringing it and sharing the clipboard are
the user's decisions: do them only when asked.
