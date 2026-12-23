# Settings

- **Settings** (**Super + comma**, or the gear in the control centre) is the
  one place for everything: the desktop (bar, dock, look, clock, lock
  screen, screenshots, search, battery and notifications, on the Desktop
  page) and the system (displays, connections, input, keybinds, graphics and
  power, window manager, updates, and **Agents**).
- **System > Default apps**: which app opens links, pictures, music, PDFs, text
  and so on. In a terminal: `toren default-apps`.
- **System > Startup apps**: apps that start when you log in.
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
