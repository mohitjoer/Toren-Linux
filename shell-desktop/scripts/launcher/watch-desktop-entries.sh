#!/usr/bin/env bash
# Prints "changed" whenever a .desktop file is added, removed or edited in any
# applications directory, including one created after the shell started.
# It sleeps on `gio monitor` rather than rescanning, so it costs nothing while
# idle. The parent check ends it if the shell dies without stopping it.
set -u

data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
roots=("$data_home/applications" "$data_home/flatpak/exports/share/applications")
IFS=: read -r -a data_dirs <<< "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
for d in "${data_dirs[@]}"; do
    [ -n "$d" ] && roots+=("$d/applications")
done

signature() {
    find -H "${roots[@]}" -name '*.desktop' -printf '%p %s %T@\n' 2>/dev/null | sort
}

monitor=
fd=
stop_monitor() {
    [ -n "$monitor" ] && kill "$monitor" 2>/dev/null
    [ -n "$fd" ] && exec {fd}<&-
    monitor=
    fd=
}
trap stop_monitor EXIT
trap 'exit 0' TERM INT HUP

prev=$(signature)
while kill -0 "$PPID" 2>/dev/null; do
    # gio does not watch subdirectories, so name each one. A root that does not
    # exist yet is watched too, and reported once it appears.
    args=()
    while IFS= read -r dir; do
        args+=(-d "$dir")
    done < <({ printf '%s\n' "${roots[@]}"; find -H "${roots[@]}" -type d 2>/dev/null; } | sort -u)
    exec {fd}< <(exec gio monitor "${args[@]}" 2>/dev/null)
    monitor=$!

    # Let the watches settle and a burst of changes finish, then compare. This
    # also catches anything that changed while no monitor was running.
    sleep 0.5
    cur=$(signature)
    if [ "$cur" != "$prev" ]; then
        prev=$cur
        printf 'changed\n'
    fi

    while kill -0 "$PPID" 2>/dev/null; do
        if read -r -t 60 -u "$fd" _; then
            break
        elif [ $? -le 128 ]; then
            # gio is missing or stopped: fall back to a slow rescan.
            sleep 30
            break
        fi
    done
    stop_monitor
done
