# Settings

- **Settings** (**Super + comma**, or the gear in the control centre) is the
  one place for everything, including what used to be in Tweaks. Its groups
  are **General**, **Appearance**, **Bar & panels**, **Windows** (**Look &
  layout**, **Window rules**, **App overrides**), **Shortcuts**, **Keyboard &
  mouse**, **Sound & notifications**, **Displays & graphics** (**Displays**,
  **Graphics**), **Battery & power** (**Battery**, **Power mode**,
  **Performance**), **Network & devices** (**Connections**, **Phone**,
  **Printers**, **Firewall**), **Lock & login** (**Lock screen**, **Users**),
  **Apps** (**Default apps**, **Startup apps**), **AI** (**AI tools**, **AI
  control**), and **System** (**About**, **Updates**, **Storage**, **Linux
  kernel**, **Fastfetch**).
- **Network & devices > Phone**: connect an Android phone or an iPhone. Turn
  on **Connect to phones**. On Android, scan the QR code under **GET THE APP**
  (**An app of your own**) to install the Toren Connect app made for this
  computer. On iPhone, click **Show code** under **IPHONE** and scan it with
  the phone's camera (requires Toren Connect). Then the phone's notifications,
  calls, music and battery show up here, and files, links and text go both
  ways, over Wi-Fi or Bluetooth. Each part has its own switch on that page.
  In a terminal: `toren-connect --help`.
- **Apps > Default apps**: which app opens links, pictures, music, PDFs, text
  and so on. In a terminal: `toren default-apps`.
- **Apps > Startup apps**: apps that start when you log in.
- **System > Storage**: what fills the disk, and freeing some of it. In a
  terminal: `toren storage`.
- **Your desktop settings file** is `~/.config/toren/desktop/config.json`;
  Settings writes it, and the desktop reloads it when it changes.
- **Hyprland** (gaps, borders, window rules, monitors, keyboard layout): put
  your changes in `~/.config/toren/hyprland/user.lua` (or `user.conf` on
  Hyprland builds before 0.57, which read the older config format); it is
  read after Toren's files, so yours win over them. `hyprctl reload`
  applies them.
- **From a terminal**: `toren config get SCHEMA KEY` reads a GSettings
  value, and `toren config set SCHEMA KEY VALUE` writes one (for example
  the `org.toren.shell` and `org.toren.desktop` schemas).

Never edit files under `/usr/share/toren`: every update replaces them. Your
files in your home folder survive every update.
