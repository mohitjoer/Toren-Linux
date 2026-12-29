# Put the Toren logo on screen before services stop, and keep it there until the
# machine is off. Sourced by /etc/runit/3, so nothing here may exit.
if command -v plymouthd >/dev/null 2>&1 && command -v plymouth >/dev/null 2>&1; then
    if ! plymouth --ping 2>/dev/null; then
        # tty1 still holds the boot's text and a login prompt. Wipe it first, or
        # it is on screen from the switch until the logo is drawn.
        printf '\033[2J\033[H\033[?25l' 2>/dev/null >/dev/tty1 || true
        # A desktop that is still running can keep the screen, and chvt would
        # then wait for it for ever, with no service stopped yet.
        timeout 2 chvt 1 2>/dev/null || true
        plymouthd --mode=shutdown --tty=/dev/tty1 2>/dev/null || true
    fi
    plymouth show-splash 2>/dev/null || true
fi
