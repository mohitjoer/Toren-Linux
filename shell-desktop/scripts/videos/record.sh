#!/usr/bin/env bash
# Record the screen with wf-recorder. Running it again stops the recording.
#   record.sh [--region "X,Y WxH" | --fullscreen] [--sound]
# With neither --region nor --fullscreen, slurp asks for a region.

CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/toren/desktop/config.json"

say() { notify-send "$1" "$2" -a 'Recorder'; }

if pkill -INT -x wf-recorder; then
    exit 0 # the script that started it says where the file is
fi

if ! command -v wf-recorder >/dev/null; then
    say "Cannot record the screen" "wf-recorder is not installed. Install it with: sudo xbps-install -S wf-recorder"
    exit 1
fi

region="" sound=0 fullscreen=0
while [ $# -gt 0 ]; do
    case "$1" in
        --region)
            region="$2"
            if [ -z "$region" ]; then
                say "Recording cancelled" "No region specified for --region"
                exit 1
            fi
            shift ;;
        --sound) sound=1 ;;
        --fullscreen) fullscreen=1 ;;
    esac
    shift
done

dir="$(jq -r '.screenRecord.savePath // empty' "$CONFIG_FILE" 2>/dev/null)"
dir="${dir:-$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")}"
file="$dir/recording_$(date '+%Y-%m-%d_%H.%M.%S').mp4"
if ! mkdir -p "$dir" || [ ! -w "$dir" ]; then
    say "Cannot record the screen" "Cannot save to $dir"
    exit 1
fi

args=(--pixel-format yuv420p -f "$file")
if [ "$fullscreen" = 1 ]; then
    args+=(-o "$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')")
else
    if [ -z "$region" ] && ! region="$(slurp 2>/dev/null)"; then
        say "Recording cancelled" "Selection was cancelled"
        exit 1
    fi
    args+=(--geometry "$region")
fi
# what is playing: the monitor of the output in use, not of every output
[ "$sound" = 1 ] && args+=(--audio="$(pactl get-default-sink).monitor")

say "Recording the screen" "Press the record button again to stop"
log="$(wf-recorder "${args[@]}" 2>&1)"
if [ -s "$file" ]; then
    say "Recording saved" "$file"
else
    say "Recording failed" "$(tail -n 1 <<<"$log")"
    exit 1
fi
