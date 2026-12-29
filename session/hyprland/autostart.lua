hl.on("hyprland.start", function()
    -- The boot logo, until the desktop is up. First, so that nothing shows before it.
    hl.exec_cmd('[ -e "$XDG_RUNTIME_DIR/toren-desktop-up" ] || exec quickshell -p /usr/share/toren/shell-desktop/cover')
    -- The password prompt: polkit accepts it only from inside this session.
    hl.exec_cmd("command -v quickshell >/dev/null 2>&1 && exec quickshell -p /usr/share/toren/shell-desktop/polkit.qml")
    hl.exec_cmd("command -v toren-monitor >/dev/null 2>&1 && toren-monitor autoscale --at-login")
    hl.exec_cmd("command -v toren-cmd-folders >/dev/null 2>&1 && toren-cmd-folders")
    hl.exec_cmd("command -v toren-cmd-nightlight >/dev/null 2>&1 && toren-cmd-nightlight restore")
    hl.exec_cmd("command -v plymouth >/dev/null 2>&1 && (plymouth --quit 2>/dev/null || sudo -n plymouth --quit 2>/dev/null || sudo -n pkill -9 -x plymouthd 2>/dev/null || true)")
    -- Live ISO: open the graphical installer straight away (as Ubuntu's live
    -- session does); closing it leaves the live desktop to try. Installed
    -- system: the first-run welcome tour. The preload reads the system image
    -- into memory meanwhile and checks it, so that an install need not wait.
    hl.exec_cmd([[sh -c 'if [ -f /etc/toren-live ] || grep -qE "boot=live|live" /proc/cmdline 2>/dev/null; then (sleep 5; exec sudo -n /usr/share/toren/session/toren-live-preload) >/dev/null 2>&1 & (command -v notify-send >/dev/null 2>&1 && sleep 2 && notify-send -u normal -a "Toren Linux" "Welcome to Toren Linux" "Install Toren Linux, or close the installer to try the live system first. Reopen it any time from the desktop or launcher.") & command -v toren-installer-ui >/dev/null 2>&1 && sleep 1 && toren-installer-ui; else /usr/bin/toren-welcome --if-first-run; fi']])
    hl.exec_cmd("command -v swaybg >/dev/null 2>&1 && swaybg -i ~/.config/toren/current/background -m stretch")
end)
