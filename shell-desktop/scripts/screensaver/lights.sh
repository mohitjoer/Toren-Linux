#!/bin/sh
# Turns the screen's backlight down to 5% and the keyboard's off, holds them
# there until standard input closes, then puts them back. A light somebody
# changed meanwhile (a brightness key, the idle dim ending) is left as it is.
command -v brightnessctl >/dev/null 2>&1 || { cat >/dev/null; exit 0; }

held=
hold() { # DEVICE VALUE
    was=$(brightnessctl -d "$1" get 2>/dev/null) || return 0
    [ "$was" -gt "$2" ] || return 0
    brightnessctl -q -d "$1" set "$2" >/dev/null 2>&1 || return 0
    # Some devices round the value; compare with what they report.
    held="$held $1=$was=$(brightnessctl -d "$1" get)"
}
restore() {
    trap '' TERM INT HUP
    for light in $held; do
        dev=${light%%=*} rest=${light#*=}
        [ "$(brightnessctl -d "$dev" get)" = "${rest#*=}" ] || continue
        brightnessctl -q -d "$dev" set "${rest%=*}" >/dev/null 2>&1
    done
    exit 0
}
trap restore TERM INT HUP

for dev in $(brightnessctl -l -m -c backlight 2>/dev/null | cut -d, -f1); do
    max=$(brightnessctl -d "$dev" max)
    hold "$dev" $((max / 20 > 0 ? max / 20 : 1))
done
for dev in $(brightnessctl -l -m -c leds 2>/dev/null | cut -d, -f1 | grep kbd_backlight); do
    hold "$dev" 0
done

# In the background, so a signal is answered at once.
exec 3<&0
cat <&3 >/dev/null &
wait $!
restore
