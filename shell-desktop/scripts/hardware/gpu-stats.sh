#!/usr/bin/env bash
# One line of JSON per interval describing every GPU, for the hardware pop-up.
# It runs only while the pop-up is open.
#
# Nothing here may wake a sleeping GPU or keep an idle one awake. Names come from
# sysfs ids and pci.ids (lspci would wake the card) and a suspended card is not
# read. NVIDIA's figures need nvidia-smi, and every call restarts the card's
# sleep timer, so an idle card is left alone long enough to fall asleep.
#
# usage: gpu-stats.sh [interval-seconds]
set -u
export LC_ALL=C

interval="${1:-2.5}"
sys="${TOREN_SYSFS:-/sys}"
pci_ids="${TOREN_PCI_IDS:-/usr/share/hwdata/pci.ids}"
idle_load=5      # percent; at or below this an NVIDIA card counts as idle
idle_checks=2    # idle readings in a row before it is left alone
quiet_seconds=40 # how long it is left alone; it sleeps after about 20

value() { # the file's first line, or nothing
    local v=
    [ -r "$1" ] && read -r v 2>/dev/null < "$1"
    printf '%s' "$v"
}
number() { # a JSON number, or null
    [[ "$1" =~ ^-?[0-9]+(\.[0-9]+)?$ ]] && printf '%s' "$1" || printf null
}
text() { # a JSON string
    local s=${1//\\/\\\\}
    printf '"%s"' "${s//\"/\\\"}"
}
gpu_name() {
    awk -v v="$(value "$1/vendor")" -v d="$(value "$1/device")" '
        BEGIN { v = substr(v, 3); d = substr(d, 3); dev = "Device " d }
        /^[0-9a-f]/ { if (ven != "") exit; if ($1 == v) { sub(/^[^ ]+ +/, ""); ven = $0 }; next }
        ven != "" && /^\t[0-9a-f]/ && $1 == d { sub(/^\t[^ ]+ +/, ""); dev = $0; exit }
        END { print ven " " dev }' "$pci_ids" 2>/dev/null
}

cards=()
declare -A slot driver name idle_ms idle_at idle_count quiet_until reading
for c in "$sys"/class/drm/card[0-9] "$sys"/class/drm/card[0-9][0-9]; do
    [ -e "$c/device/vendor" ] || continue
    cards+=("$c")
    slot[$c]=$(basename "$(readlink -f "$c/device")")
    driver[$c]=$(basename "$(readlink -f "$c/device/driver")")
    name[$c]=$(gpu_name "$c/device")
    idle_count[$c]=0
    quiet_until[$c]=0
    reading[$c]=
done

# Intel reports no load, but it does count the time its GPU spent idle.
read_intel() {
    local f ms now
    for f in "$1"/gt/gt0/rc6_residency_ms "$1"/device/tile0/gt0/gtidle/idle_residency_ms; do
        [ -r "$f" ] || continue
        ms=$(value "$f")
        now=$((${EPOCHREALTIME/./} / 1000))
        if [ -n "${idle_at[$1]:-}" ] && [ "$now" -gt "${idle_at[$1]}" ]; then
            load=$((100 - 100 * (ms - idle_ms[$1]) / (now - idle_at[$1])))
            [ "$load" -lt 0 ] && load=0
            [ "$load" -gt 100 ] && load=100
        fi
        idle_ms[$1]=$ms
        idle_at[$1]=$now
        break
    done
    clock=$(value "$1/gt/gt0/rps_act_freq_mhz")
    [ "$clock" = 0 ] && clock=
}

read_amd() {
    local d="$1/device" h v
    load=$(value "$d/gpu_busy_percent")
    v=$(value "$d/mem_info_vram_used"); [ -n "$v" ] && vram_used=$((v / 1048576))
    v=$(value "$d/mem_info_vram_total"); [ -n "$v" ] && vram_total=$((v / 1048576))
    for h in "$d"/hwmon/hwmon*; do
        v=$(value "$h/temp1_input"); [ -n "$v" ] && temp=$((v / 1000))
        v=$(value "$h/power1_average"); [ -n "$v" ] || v=$(value "$h/power1_input")
        [ -n "$v" ] && power=$((v / 1000000))
        v=$(value "$h/freq1_input"); [ -n "$v" ] && clock=$((v / 1000000))
        fan=$(value "$h/fan1_input")
    done
}

read_nvidia() {
    if [ "$SECONDS" -ge "${quiet_until[$1]}" ] && [ "$first" = 0 ]; then
        reading[$1]=$(timeout 5 nvidia-smi -i "${slot[$1]}" --format=csv,noheader,nounits \
            --query-gpu=utilization.gpu,temperature.gpu,clocks.gr,power.draw,memory.used,memory.total 2>/dev/null | tr -d ' ')
        load=${reading[$1]%%,*}
        if [[ "$load" =~ ^[0-9]+$ ]] && [ "$load" -gt "$idle_load" ]; then
            idle_count[$1]=0
        elif [ $((++idle_count[$1])) -ge "$idle_checks" ]; then
            quiet_until[$1]=$((SECONDS + quiet_seconds))
        fi
    fi
    if [ "$SECONDS" -lt "${quiet_until[$1]}" ]; then
        state=idle
    else
        IFS=, read -r load temp clock power vram_used vram_total <<< "${reading[$1]}"
    fi
}

first=1
while :; do
    out=
    for c in "${cards[@]}"; do
        load= temp= clock= power= vram_used= vram_total= fan=
        state=active
        case "$(value "$c/device/power/runtime_status")" in
        suspended | suspending) state=asleep ;;
        resuming) ;;
        *)
            case "${driver[$c]}" in
            i915 | xe) read_intel "$c" ;;
            amdgpu) read_amd "$c" ;;
            nvidia) read_nvidia "$c" ;;
            esac
            ;;
        esac
        if [ "$state" = asleep ]; then
            idle_count[$c]=0
            quiet_until[$c]=0
            reading[$c]=
            idle_at[$c]=
        fi
        display=false
        for e in "$c"-*/enabled; do
            [ "$(value "$e")" = enabled ] && display=true
        done
        out+="${out:+,}{\"name\":$(text "${name[$c]}"),\"driver\":$(text "${driver[$c]}"),\"state\":\"$state\",\"display\":$display"
        out+=",\"load\":$(number "$load"),\"temp\":$(number "$temp"),\"clock\":$(number "$clock"),\"power\":$(number "$power")"
        out+=",\"vramUsed\":$(number "$vram_used"),\"vramTotal\":$(number "$vram_total"),\"fan\":$(number "$fan")}"
    done
    printf '[%s]\n' "$out"
    # The first pass shows names and states at once; loads follow right after.
    if [ "$first" = 1 ]; then first=0; sleep 0.5; else sleep "$interval"; fi
done
