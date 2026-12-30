#!/bin/sh
# The power button, from acpid (events/power). On the desktop it opens the power
# menu (session/hyprland/binds.lua), so nothing is lost by a press; anywhere else,
# as on the login screen or a text console, it shuts the computer down.
# The lid and the sleep keys are elogind's (system/elogind/90-toren-powerkey.conf).

# Somebody is logged in on a desktop, on the screen that is showing
on_desktop() {
	for s in $(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $1}'); do
		p=$(loginctl show-session "$s" -p Active -p Type -p Class 2>/dev/null) || continue
		case "$p" in *Active=yes*) ;; *) continue ;; esac
		case "$p" in *Type=wayland* | *Type=x11*) ;; *) continue ;; esac
		case "$p" in *Class=user*) return 0 ;; esac
	done
	return 1
}

case "${1:-}" in
power)
	if on_desktop; then
		logger -t toren-acpi "power button: the desktop shows its power menu"
	else
		logger -t toren-acpi "power button: shutting down"
		shutdown -P now
	fi
	;;
esac
