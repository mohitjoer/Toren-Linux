# Toren Lock

The default lock screen of Toren Linux: one still picture, one password field,
and PAM, in plain QML over Quickshell. This directory is its only source; edit
it here.

`Wallpaper.qml` is the same file as the desktop shell's
`shell-desktop/modules/common/panels/lock/Wallpaper.qml`, because both locks must
draw a still picture the same way. When changing one, copy it over the other.

`session/toren-lock_test.sh` checks the properties that matter (still-only
background, fallback, wrapper paths) and runs `lock_test.qml` when
`qmltestrunner` is installed. See [the lock screen guide](../../docs/lock.md)
for how it fits into the session.
