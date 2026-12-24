#!/usr/bin/env bash
# Record the screen with wf-recorder. Running it again stops the recording.
#   record.sh [--region "X,Y WxH" | --fullscreen] [--sound] [--quiet] [--mix [--mic]]
#   record.sh --set sound|mic on|off    while a --mix recording runs
# --mix records a sink of its own, which the two sources are linked to, so that each
# can be switched while the recording runs.
# With neither --region nor --fullscreen, slurp asks for a region.

CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/toren/desktop/config.json"

say() { notify-send "$1" "$2" -a 'Recorder'; }

mix=toren_recording
mic_muted="${XDG_RUNTIME_DIR:-/tmp}/toren-recording-mic-muted"

# The ids of the modules this script loaded, of one source or of all.
modules() { pactl list short modules 2>/dev/null | awk -v m="$1" 'index($0, m) { print $1 }' | sort -rn; }
drop() { for id in $(modules "$1"); do pactl unload-module "$id" 2>/dev/null; done; }

# A microphone that is muted is unmuted for the recording, and muted again after it.
restore_mic() {
    [ -e "$mic_muted" ] || return 0
    pactl set-source-mute "$(cat "$mic_muted")" 1
    rm -f "$mic_muted"
}

set_source() { # sound|mic on|off
    drop "media.name=toren-$1"
    [ "$1" = mic ] && restore_mic
    [ "$2" = on ] || return 0
    local from
    if [ "$1" = sound ]; then
        from="$(pactl get-default-sink 2>/dev/null)"
        [ -n "$from" ] && from="$from.monitor"
    else
        from="$(pactl get-default-source 2>/dev/null)"
        case "$from" in "" | *.monitor)
            say "No microphone" "The recording goes on without one"
            return 0 ;;
        esac
        if LC_ALL=C pactl get-source-mute "$from" | grep -q yes; then
            printf '%s' "$from" >"$mic_muted"
            pactl set-source-mute "$from" 0
        fi
    fi
    [ -n "$from" ] && pactl load-module module-loopback source="$from" sink="$mix" \
        latency_msec=30 sink_input_properties="media.name=toren-$1" >/dev/null
}

if [ "$1" = --set ]; then
    case "$2" in sound | mic) ;; *) exit 2 ;; esac
    [ -n "$(modules "sink_name=$mix")" ] && set_source "$2" "$3"
    exit 0
fi

if pkill -INT -x wf-recorder; then
    exit 0 # the script that started it says where the file is
fi

if ! command -v wf-recorder >/dev/null; then
    say "Cannot record the screen" "wf-recorder is not installed. Install it with: sudo xbps-install -S wf-recorder"
    exit 1
fi

region="" sound=0 fullscreen=0 quiet=0 mic=0 mixed=0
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
        --quiet) quiet=1 ;;
        --mic) mic=1 ;;
        --mix) mixed=1 ;;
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
state="${XDG_RUNTIME_DIR:-/tmp}/toren-recording"
finish() {
    : >"$state"
    [ "$mixed" = 1 ] || return 0
    restore_mic
    drop "$mix"
}
trap finish EXIT
if [ "$mixed" = 1 ]; then
    drop "$mix" # left by a recording that was killed
    if pactl load-module module-null-sink sink_name="$mix" \
        sink_properties=device.description=Recording >/dev/null 2>&1; then
        args+=(--audio="$mix.monitor")
        [ "$sound" = 1 ] && set_source sound on
        [ "$mic" = 1 ] && set_source mic on
    fi
elif [ "$sound" = 1 ]; then
    # what is playing: the monitor of the output in use, not of every output
    sink="$(pactl get-default-sink 2>/dev/null)"
    [ -n "$sink" ] && args+=(--audio="$sink.monitor") # no output: record without sound
fi

log="$(mktemp)"
wf-recorder "${args[@]}" >"$log" 2>&1 &
recorder=$!
# The bar shows a red timer while this file holds the start time.
date +%s >"$state"
# Stop in the notification ends this recording and no later one.
(
    [ "$quiet" = 0 ] && [ "$(notify-send "Recording the screen" "Press Print to stop" -a 'Recorder' --action=stop=Stop)" = stop ] &&
        kill -INT "$recorder"
) 2>/dev/null &
notice=$!
wait "$recorder"
status=$?
trap - EXIT
finish
pkill -P "$notice" 2>/dev/null
error="$(tail -n 1 "$log")"
rm -f "$log"
if [ "$status" = 0 ] && [ -s "$file" ]; then
    say "Recording saved" "$file"
else
    # an empty shell of a file, never real footage
    find "$file" -size -2 -delete 2>/dev/null
    say "Recording failed" "$error"
    exit 1
fi
