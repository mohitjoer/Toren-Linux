# Where each setting is

Toren has two settings windows. **Settings** (Super + comma, or the gear in the
quick settings) is for the machine. **Toren Tweaks** (from the launcher) is for
how the desktop looks, its windows and its shortcuts. Both have a search box that finds a setting by name.
A script or a keybinding can open a page: `toren-shell hub open SECTION`, with the
section from the last column.

## Settings: pages

| Page | What is on it | Section |
| --- | --- | --- |
| **General** | Wallpaper and time zone; notifications on one screen, limits on loud volume, microphone volume and mute; battery warnings, charge limit, suspend when empty; scroll speed, the terminal Super + Return opens, the on-screen keyboard; screenshot folder, web search, launcher prefixes | `global` |
| **Updates** | Check for a new Toren, install it, choose the stable or unstable channel | `updates` |
| **Displays** | Resolution, refresh rate, scale, rotation, position, mirroring, night light, saved profiles | `displays` |
| **Connections** | Wi-Fi, Bluetooth, hotspot | `connections` |
| **Phone** | Connect a phone: see [`phone.md`](phone.md) | `phone` |
| **Input** | Keyboard layout and repeat, mouse speed, touchpad tap, natural scroll, gestures, cursor size | `input` |
| **Printers** | Add, remove and test printers | `printers` |
| **Graphics & Power** | Power mode, processor profiles, graphics mode (hybrid, integrated, discrete), missing graphics driver, battery health | `gpu` |
| **Lock screen** | Lock and login wallpaper, when to dim, lock, turn the screen off and suspend, security keys | `lockscreen` |
| **Users** | Add people, change a password or picture, who is an administrator | `users` |
| **Firewall** | What may connect to this machine | `firewall` |
| **Default apps** | Which app opens links, pictures, music, videos, PDFs and text | `default-apps` |
| **Startup apps** | Apps and commands that start at login | `startup` |
| **Storage** | What fills the disk; empty the trash and the package cache | `storage` |
| **Performance** | Fewer effects, for a slow machine or a longer battery | `performance` |
| **Linux kernel** | The version that runs; switch between the standard and the newest | `kernel` |
| **Fastfetch** | The system summary a terminal shows | `fastfetch` |
| **AI tools** | The default assistant, Toren's skills in coding tools, API keys, the machine map | `ai` |
| **AI control** | Let an assistant open apps, manage windows and set the volume | `agent-desktop` |
| **About** | Version, hardware, licence | `about` |

## Toren Tweaks: pages

| Page | What is on it |
| --- | --- |
| **Theme** | Named looks, the colour scheme, whether apps and the terminal follow the wallpaper's colours |
| **Style** | Transparency, rounded corners, parallax, the size of the overview |
| **Bar & dock** | Bar at the top, bottom or side, hide the bar or the dock, tray icons, what the bar shows |
| **Side panels** | Quick settings layout, volume, brightness and microphone sliders, open from the screen's corners |
| **Fonts** | The system font and its size |
| **Clock & light** | 12 or 24 hours, seconds, the date, the clock on the desktop, night light on a schedule |
| **Popups & sound** | How long notifications stay, the volume popup, the sound theme |
| **Screenshots** | How the screenshot selection behaves |
| **Window Manager** | Gaps, borders, rounded window corners, blur, shadow, animations, default layout (section `windowmanager`) |
| **Window Rules** | Always float, pin or place an app's windows (`windowrules`) |
| **App Overrides** | Opacity and blur for one app (`appoverrides`) |
| **Keybinds** | See and change every shortcut (`keybinds`) |

## Common wishes

- Change the wallpaper: Super + W; a random one: Super + Shift + W. The colours follow it.
- Dark or light theme: the switch in the quick settings (Super + Escape), or a named
  look in Toren Tweaks, **Theme** (`toren theme set` lists them).
- Keep the dock always visible: Toren Tweaks, **Bar & dock**, **Always show**.
- Battery charge limit: Settings, **General**, Battery, or `toren power threshold 80`.
- Microphone too quiet or muted: Settings, **General**, Alerts & sound.
- The screen turns off too soon: Settings, **Lock screen**.
- Text too small: Toren Tweaks, **Fonts**, for text; Settings, **Displays**, Scale, for everything.
- Another person on this computer: Settings, **Users**, or `sudo toren user add NAME` makes a
  user account.
