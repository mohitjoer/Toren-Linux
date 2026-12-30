# Keyboard shortcuts

Super is the Windows key. Super + K shows the live list, with any the user
changed; Toren Tweaks, Keybinds changes them. This is Toren's default set.

## Desktop and apps

| Keys | What it does |
| --- | --- |
| Super + Space | Launcher: open an app, search, calculate |
| Super + Escape, Super + N | Quick settings |
| Super + comma | Settings |
| Super + K | All shortcuts |
| Super + L | Lock the screen |
| Ctrl + Alt + Delete | Log out, suspend, restart, power off |
| Super + Return, Super + T | Terminal |
| Super + E | Files |
| Super + B | Browser |
| Super + O | Notes |
| Ctrl + Shift + Escape | Resource monitor: what uses the processor and memory |
| Super + W | Choose a wallpaper |
| Super + Shift + W | A random wallpaper |
| Super + F1 | The welcome tour |
| Super + Z | Toren Assistant: chat with an AI |

## Clipboard and screenshots

| Keys | What it does |
| --- | --- |
| Super + C, Super + X, Super + V | Copy, cut and paste, also in a terminal |
| Super + A | Select all |
| Super + Shift + C, Super + Ctrl + V | Clipboard history |
| Print, Super + Shift + S | Screenshot: select, annotate, save |
| Shift + Print | The whole screen |
| Super + Shift + T | Copy the text out of a part of the screen (OCR) |

## Windows

| Keys | What it does |
| --- | --- |
| Super + Q | Close the window |
| Super + F | Fullscreen |
| Super + D | Maximise |
| Alt + Tab | Switch windows |
| Super + Tab | Every workspace and window |
| Super + Left | Focus the window on that side (any arrow) |
| Super + Shift + Left | Move the window to that side (any arrow) |
| Super + Ctrl + Left | Resize the window (any arrow) |
| Super + R | Resize mode: arrows, then Escape |
| Super + Alt + A | Float all windows of the workspace, or tile them again |
| Super + J | Split the other way |
| Super + G | Group windows into tabs |
| Super + Alt + C | Centre a floating window |
| Super + Shift + P | Keep a floating window on every workspace |

Super with the left mouse button drags a window, with the right one resizes it.

## Workspaces and screens

| Keys | What it does |
| --- | --- |
| Super + {n} | Go to that workspace (1 to 9, and 0 for 10) |
| Super + Alt + {n} | Send the window there and follow it |
| Super + Shift + {n} | Send the window there and stay |
| Super + Prior, Super + Next | The previous or next workspace (Page Up, Page Down) |
| Super + H | Hide the window in the scratchpad, or bring it back |
| Super + Alt + H | Show or hide the scratchpad |
| Super + Alt + Left | Focus the screen on that side (any arrow) |
| Super + Alt + Shift + Left | Send the window to that screen (any arrow) |
| Super + P | Mirror or extend the screens |

## Sound

| Keys | What it does |
| --- | --- |
| Super + Shift + A | Restart the sound when it stops working |

## Adding a shortcut

Toren Tweaks, Keybinds is the easy way. By hand, add a line to
`~/.config/toren/hyprland/user.lua`, then run `hyprctl reload`:

```lua
hl.bind("SUPER + Y", hl.dsp.exec_cmd("firefox"), { description = "Firefox" })
```

Pick keys the lists above do not use.
