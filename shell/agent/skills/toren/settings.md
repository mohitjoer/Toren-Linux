# Where each setting is

**Settings** (Super + comma, or the gear in the quick settings) has every setting: the
machine, how the desktop looks, its windows and its shortcuts. Its search box finds a setting by name.
A script or a keybinding can open a page: `toren-shell hub open SECTION`, with the
section from the last column.

## Pages

| Page | What is on it | Section |
| --- | --- | --- |
| **General** | Time zone, 12 or 24 hours; web search, search by typing a sign first; the screenshot folder and how an area is selected | `global` |
| **Appearance** | Wallpaper, named looks, the colour scheme and what follows it; rounded corners, transparency, parallax; the system font and its size; the clock on the desktop | `desktop-shell` |
| **Bar & panels** | Where the bar is, its design, thickness, frame and hiding; what is on it; the dock; quick settings, sliders and screen corners | `panels` |
| **Sound & notifications** | Microphone volume and mute, limits on loud volume, the sound theme; how long notifications and the volume popup stay, and on which screen | `sound` |
| **Battery** | Health and use, charge limit, warnings, suspend when nearly empty | `battery` |
| **Power mode** | Performance, balanced or eco; what each processor profile does | `power` |
| **Look & layout** | Gaps, borders, rounded window corners, blur, shadow, animations, default layout | `windowmanager` |
| **Window rules** | Always float, pin or place an app's windows | `windowrules` |
| **App overrides** | Opacity and blur for one app | `appoverrides` |
| **Shortcuts** | See and change every shortcut | `keybinds` |
| **Updates** | Check for a new Toren, install it, choose the stable or unstable channel | `updates` |
| **Displays** | Resolution, refresh rate, scale, rotation, position, mirroring, night light and its times, saved profiles | `displays` |
| **Connections** | Wi-Fi, Bluetooth, hotspot | `connections` |
| **Phone** | Connect a phone: see [`phone.md`](phone.md) | `phone` |
| **Keyboard & mouse** | Keyboard layout and repeat, mouse speed, touchpad tap, natural scroll, gestures, cursor size, scroll speed, the on-screen keyboard | `input` |
| **Printers** | Add, remove and test printers | `printers` |
| **Graphics** | Missing graphics driver, graphics mode (hybrid or performance), tuning | `gpu` |
| **Lock screen** | Lock and login wallpaper, when to dim, lock, turn the screen off and suspend, security keys | `lockscreen` |
| **Users** | Add people, change a password or picture, who is an administrator | `users` |
| **Firewall** | What may connect to this machine | `firewall` |
| **Default apps** | Which app opens links, pictures, music, videos, PDFs and text; the terminal for commands run from search | `default-apps` |
| **Startup apps** | Apps and commands that start at login | `startup` |
| **Storage** | What fills the disk; empty the trash and the package cache | `storage` |
| **Performance** | Fewer effects, for a slow machine or a longer battery | `performance` |
| **Linux kernel** | The version that runs; switch between the standard and the newest | `kernel` |
| **Fastfetch** | The system summary a terminal shows | `fastfetch` |
| **AI tools** | The default assistant, Toren's skills in coding tools, API keys, the machine map | `ai` |
| **AI control** | Let an assistant open apps, manage windows and set the volume | `agent-desktop` |
| **About** | Version, hardware, licence | `about` |

## Common wishes

- Change the wallpaper: Super + W; a random one: Super + Shift + W. The colours follow it.
- Dark or light theme: the switch in the quick settings (Super + Escape), or a named
  look in Settings, **Appearance**, Theme (`toren theme set` lists them).
- Keep the dock always visible: Settings, **Bar & panels**, Dock, **Always show**.
- Battery charge limit: Settings, **Battery**, or `toren power threshold 80`.
- Microphone too quiet or muted: Settings, **Sound & notifications**.
- The screen turns off too soon: Settings, **Lock screen**.
- Text too small: Settings, **Appearance**, for text; **Displays**, Scale, for everything.
- Another person on this computer: Settings, **Users**, or `sudo toren user add NAME` makes a
  user account.
