#!/usr/bin/env bash
# Fixture test for toren-monitor's display persistence across a reboot and a
# power-cycled TV (issue #152). A layout saved from the Displays page must come
# back at the next login even when the external display is absent, reports a
# different serial, or returns on a different connector -- the reported case is
# an LG TV over HDMI that reverts on every reboot. Also guards the two matching
# hazards: an EDID-less display must key on its connector (never the bare "||"),
# and booting the same disk on another machine must not drape one panel's
# settings over a different panel on the same port. Runs in fixture mode
# (TOREN_MONITOR_JSON), so no live compositor is needed.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
mon="$here/toren-monitor"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

conf="$tmp/monitors-auto.conf"
export TOREN_MONITORS_CONF="$conf"
export TOREN_MONITORS_DIR="$tmp/profiles"
export TOREN_MONITORS_APPLIED="$tmp/applied.json"
export TOREN_MONITORS_USER="$tmp/none-user.conf"
export TOREN_MONITOR_VM=0

fail() { echo "FAIL: $1" >&2; exit 1; }
has() { grep -qF -- "$2" "$1" || fail "$3"; }
hasnt() { grep -qF -- "$2" "$1" && fail "$3" || true; }

# Laptop panel + LG TV over HDMI, both live (the state when the user opens the
# Displays page and applies a layout). The TV reports an empty serial, as many do.
cat >"$tmp/both.json" <<'JSON'
[
  {"name":"eDP-1","make":"Acme","model":"Panel","serial":"LP01","width":2560,"height":1600,"refreshRate":60.0,"x":0,"y":0,"scale":1.6,"transform":0,"vrr":false,"disabled":false,"focused":true,"mirrorOf":"none","physicalWidth":300,"physicalHeight":188,"availableModes":["2560x1600@60.00Hz"],"colorManagementPreset":"srgb","sdrBrightness":1.0},
  {"name":"HDMI-A-1","make":"LG Electronics","model":"LG TV SSCR2","serial":"","width":1920,"height":1080,"refreshRate":60.0,"x":2560,"y":0,"scale":1.0,"transform":0,"vrr":false,"disabled":false,"focused":false,"mirrorOf":"none","physicalWidth":1600,"physicalHeight":900,"availableModes":["3840x2160@60.00Hz","1920x1080@60.00Hz","1920x1080@120.00Hz"],"colorManagementPreset":"srgb","sdrBrightness":1.0}
]
JSON

# Reboot: TV asleep / not yet probed at login -> only the panel is live.
cat >"$tmp/absent.json" <<'JSON'
[
  {"name":"eDP-1","make":"Acme","model":"Panel","serial":"LP01","width":2560,"height":1600,"refreshRate":60.0,"x":0,"y":0,"scale":1.6,"transform":0,"vrr":false,"disabled":false,"focused":true,"mirrorOf":"none","physicalWidth":300,"physicalHeight":188,"availableModes":["2560x1600@60.00Hz"],"colorManagementPreset":"srgb","sdrBrightness":1.0}
]
JSON

# Reboot: TV present but reporting a different serial (LG TVs vary or blank it).
cat >"$tmp/serial.json" <<'JSON'
[
  {"name":"eDP-1","make":"Acme","model":"Panel","serial":"LP01","width":2560,"height":1600,"refreshRate":60.0,"x":0,"y":0,"scale":1.6,"transform":0,"vrr":false,"disabled":false,"focused":true,"mirrorOf":"none","physicalWidth":300,"physicalHeight":188,"availableModes":["2560x1600@60.00Hz"],"colorManagementPreset":"srgb","sdrBrightness":1.0},
  {"name":"HDMI-A-1","make":"LG Electronics","model":"LG TV SSCR2","serial":"0x01010101","width":1920,"height":1080,"refreshRate":60.0,"x":2560,"y":0,"scale":1.0,"transform":0,"vrr":false,"disabled":false,"focused":false,"mirrorOf":"none","physicalWidth":1600,"physicalHeight":900,"availableModes":["3840x2160@60.00Hz","1920x1080@60.00Hz","1920x1080@120.00Hz"],"colorManagementPreset":"srgb","sdrBrightness":1.0}
]
JSON

# Reboot: TV back on a different connector, same identity.
cat >"$tmp/renamed.json" <<'JSON'
[
  {"name":"eDP-1","make":"Acme","model":"Panel","serial":"LP01","width":2560,"height":1600,"refreshRate":60.0,"x":0,"y":0,"scale":1.6,"transform":0,"vrr":false,"disabled":false,"focused":true,"mirrorOf":"none","physicalWidth":300,"physicalHeight":188,"availableModes":["2560x1600@60.00Hz"],"colorManagementPreset":"srgb","sdrBrightness":1.0},
  {"name":"HDMI-A-2","make":"LG Electronics","model":"LG TV SSCR2","serial":"","width":1920,"height":1080,"refreshRate":60.0,"x":2560,"y":0,"scale":1.0,"transform":0,"vrr":false,"disabled":false,"focused":false,"mirrorOf":"none","physicalWidth":1600,"physicalHeight":900,"availableModes":["3840x2160@60.00Hz","1920x1080@60.00Hz","1920x1080@120.00Hz"],"colorManagementPreset":"srgb","sdrBrightness":1.0}
]
JSON

# The Displays-page layout: TV kept at 1080p to the right of the 1.6x panel.
layout='[
  {"id":"Acme|Panel|LP01","output":"eDP-1","mode":"2560x1600@60","position":"0x0","scale":1.6,"transform":0,"vrr":0,"mirror":"none","disabled":false},
  {"id":"LG Electronics|LG TV SSCR2|","output":"HDMI-A-1","mode":"1920x1080@60","position":"2560x0","scale":1,"transform":0,"vrr":0,"mirror":"none","disabled":false}
]'

apply_both() { TOREN_MONITOR_JSON="$tmp/both.json" "$mon" apply "$layout" >/dev/null; }
login() { TOREN_MONITOR_JSON="$tmp/$1" "$mon" autoscale >/dev/null 2>&1; }

# --- live: every part of a rule reaches Hyprland, not only the first four ------
mkdir -p "$tmp/bin"
cat >"$tmp/bin/hyprctl" <<STUB
#!/bin/sh
case "\$1" in monitors) cat "$tmp/both.json" ;; eval) printf '%s\\n' "\$2" >>"$tmp/eval.log" ;; esac
STUB
chmod +x "$tmp/bin/hyprctl"
PATH="$tmp/bin:$PATH" TOREN_MONITORS_CONF="$tmp/live.conf" "$mon" mirror eDP-1 >/dev/null
has "$tmp/eval.log" 'output = "HDMI-A-1", mode = "preferred", position = "auto", scale = "1", mirror = "eDP-1", transform = 0, disabled = false })' \
  "mirroring did not ask Hyprland for a mirror"
PATH="$tmp/bin:$PATH" TOREN_MONITORS_CONF="$tmp/live.conf" TOREN_MONITORS_APPLIED="$tmp/live-applied.json" "$mon" apply \
  '[{"output":"HDMI-A-1","mode":"1920x1080@60","position":"0x0","scale":1,"transform":1,"vrr":1,"cm":"hdr","sdrbrightness":1.3}]' >/dev/null
has "$tmp/eval.log" 'transform = 1, vrr = 1, bitdepth = 10, cm = "hdr", sdrbrightness = 1.3, mirror = "", disabled = false })' \
  "rotation, VRR or HDR was not applied live"

# Hyprland can check the generated file only while it still reads hyprlang
# (0.57 reads Lua, and calls every such file broken).
reads_hyprlang() {
  command -v Hyprland >/dev/null 2>&1 || return 1
  printf 'monitor = , preferred, auto, 1\n' >"$tmp/plain.conf"
  Hyprland --verify-config -c "$tmp/plain.conf" 2>&1 | grep -q 'config ok'
}

# --- missing output: an absent TV keeps its saved stanza, and the panel keeps
# its own applied settings (the "HDMI reverts, laptop is fine" report). ---------
apply_both
login absent.json
has "$conf" 'monitor = HDMI-A-1,1920x1080@60,' \
  "an absent TV's saved stanza was dropped at login (reverts like freshly connected)"
has "$conf" ',2560x0,' "the absent TV lost its saved position"
has "$conf" 'monitor = eDP-1,2560x1600@60,0x0,1.6' \
  "the panel lost its own applied settings"

# --- identity: a drifting serial still resolves to the same TV by make|model ---
apply_both
login serial.json
has "$conf" 'monitor = HDMI-A-1,1920x1080@60,2560x0,' \
  "a serial-drifted TV was treated as a new display and reset from its saved layout"
grep -qF 'monitor = HDMI-A-1,highrr,' "$conf" \
  && fail "the TV was reset to the DPI/highrr fallback instead of its saved mode" || true

# --- identity: a connector rename remaps the saved stanza to the new connector -
apply_both
login renamed.json
has "$conf" 'monitor = HDMI-A-2,1920x1080@60,2560x0,' \
  "a renamed connector was not remapped to the saved TV settings"
hasnt "$conf" 'monitor = HDMI-A-1,' "the stale connector name survived a rename"

# --- baseline: exact identity round-trips unchanged ---------------------------
apply_both
login both.json
has "$conf" 'monitor = HDMI-A-1,1920x1080@60,2560x0,' \
  "an exact-identity login did not recall the saved TV settings"

# --- connector fallback: a display with no EDID keys on its connector, so a
# match key is never the bare "||" that every EDID-less output would collide on,
# and its applied layout is recalled. ------------------------------------------
cat >"$tmp/noedid.json" <<'JSON'
[
  {"name":"HDMI-A-1","make":"","model":"","serial":"","width":1920,"height":1080,"refreshRate":60.0,"x":0,"y":0,"scale":1.0,"transform":0,"vrr":false,"disabled":false,"focused":true,"mirrorOf":"none","physicalWidth":0,"physicalHeight":0,"availableModes":["1920x1080@60.00Hz"],"colorManagementPreset":"srgb","sdrBrightness":1.0}
]
JSON
idval="$(TOREN_MONITOR_JSON="$tmp/noedid.json" "$mon" list | jq -r '.[0].id')"
[[ $idval == "HDMI-A-1" ]] || fail "an EDID-less display keyed on '$idval', not its connector"
noedid_layout='[{"id":"HDMI-A-1","output":"HDMI-A-1","mode":"1920x1080@60","position":"0x0","scale":1,"transform":0,"vrr":0,"mirror":"none","disabled":false}]'
TOREN_MONITORS_APPLIED="$tmp/noedid-applied.json" TOREN_MONITOR_JSON="$tmp/noedid.json" "$mon" apply "$noedid_layout" >/dev/null
TOREN_MONITORS_APPLIED="$tmp/noedid-applied.json" TOREN_MONITOR_JSON="$tmp/noedid.json" "$mon" autoscale >/dev/null 2>&1
has "$conf" 'monitor = HDMI-A-1,1920x1080@60,' \
  "an EDID-less display did not recall its connector-keyed layout"

# --- another machine, same disk: a different panel on eDP-1 must NOT inherit the
# saved layout; DPI/live scaling wins, and the TV stanza must not leak onto it. -
cat >"$tmp/other.json" <<'JSON'
[
  {"name":"eDP-1","make":"Other","model":"Slab","serial":"S9","width":1920,"height":1080,"refreshRate":60.0,"x":0,"y":0,"scale":1.0,"transform":0,"vrr":false,"disabled":false,"focused":true,"mirrorOf":"none","physicalWidth":510,"physicalHeight":287,"availableModes":["1920x1080@60.00Hz"],"colorManagementPreset":"srgb","sdrBrightness":1.0}
]
JSON
apply_both
login other.json
has "$conf" 'monitor = eDP-1,' "the live panel got no stanza on an unrelated machine"
hasnt "$conf" ',2560x0,' "the saved TV stanza leaked onto an unrelated machine"
hasnt "$conf" 'monitor = eDP-1,2560x1600@60,' \
  "a different panel on eDP-1 wrongly inherited the saved panel's mode"

# --- the writer: every extra Hyprland takes, and nothing a name can smuggle in ---
hub='[
  {"id":"A|B|1","output":"DP-1","mode":"3840x2160@60","position":"0x0","scale":1,"transform":1,"vrr":1,"mirror":"none","cm":"hdr","sdrbrightness":1.3,"disabled":false},
  {"id":"A|B|2","output":"DP-2","mode":"1920x1080@60","position":"2160x0","scale":1,"transform":0,"vrr":0,"mirror":"DP-1","disabled":false},
  {"id":"A|B|3","output":"DP-3","disabled":true},
  {"id":"A|B|4","output":"DP-4,disable\nmonitor = ,preferred,auto,9","mode":"1920x1080@60","position":"0x0","scale":1,"disabled":false}
]'
# (no cvt: a mode the fixture panel does not advertise would become a modeline)
TOREN_MONITOR_CVT=/nonexistent TOREN_MONITOR_JSON="$tmp/both.json" "$mon" apply "$hub" >/dev/null
has "$conf" 'monitor = DP-1,3840x2160@60,0x0,1,transform,1,vrr,1,bitdepth,10,cm,hdr,sdrbrightness,1.3' "the rotated VRR HDR monitor lost an argument"
has "$conf" 'monitor = DP-2,1920x1080@60,2160x0,1,mirror,DP-1,bitdepth,8,cm,srgb,sdrbrightness,1' "the mirror or the sRGB reset was not written"
has "$conf" 'monitor = DP-3,disable' "a disabled output was not written as disable"
has "$conf" 'monitor = , preferred, auto, 1' "the hotplug catch-all is missing"
has "$conf" 'env = GDK_SCALE,' "GDK_SCALE was not written"
hasnt "$conf" 'DP-4' "an output name with a comma and a newline got into the file"
# the file is valid hyprlang, when a compositor binary is here to say so
if reads_hyprlang; then
  printf 'source = %s\n' "$conf" >"$tmp/verify.conf"
  Hyprland --verify-config -c "$tmp/verify.conf" 2>&1 | grep -q 'config ok' || fail "Hyprland rejects the generated monitors-auto.conf"
fi

echo "monitor-persist: all checks passed"

# --- custom resolution: a WxH@rate mode the panel does NOT advertise becomes a
# CVT modeline (so Hyprland forces it instead of ignoring it); an advertised mode
# passes through unchanged. A stub cvt keeps libxcvt out of it. ------------------
cat >"$tmp/cvt" <<'CVT'
#!/usr/bin/env bash
w="$2"; h="$3"
printf 'Modeline "%sx%sR"  241.50  %s 2608 2640 2720  %s 1443 1448 1481 +hsync -vsync\n' "$w" "$h" "$w" "$h"
CVT
chmod +x "$tmp/cvt"
cat >"$tmp/live.json" <<'JSON'
[
  {"name":"eDP-1","make":"A","model":"P","serial":"1","width":2560,"height":1440,"refreshRate":60.0,"x":0,"y":0,"scale":1.0,"transform":0,"vrr":false,"disabled":false,"focused":true,"mirrorOf":"none","availableModes":["2560x1440@60.00Hz"]},
  {"name":"DP-1","make":"B","model":"Q","serial":"2","width":1920,"height":1080,"refreshRate":60.0,"x":2560,"y":0,"scale":1.0,"transform":0,"vrr":false,"disabled":false,"focused":false,"mirrorOf":"none","availableModes":["1920x1080@60.00Hz"]}
]
JSON
custom='[
  {"id":"A|P|1","output":"eDP-1","mode":"2560x1440@120","position":"0x0","scale":1,"transform":0,"vrr":0,"mirror":"none","disabled":false},
  {"id":"B|Q|2","output":"DP-1","mode":"1920x1080@60","position":"2560x0","scale":1,"transform":0,"vrr":0,"mirror":"none","disabled":false}
]'
TOREN_MONITOR_JSON="$tmp/live.json" TOREN_MONITOR_CVT="$tmp/cvt" \
  TOREN_MONITORS_APPLIED="$tmp/custom-applied.json" "$mon" apply "$custom" >/dev/null
has "$conf" 'monitor = eDP-1,modeline 241.50 2560 2608 2640 2720 1440 1443 1448 1481 +hsync -vsync,0x0,1' \
  "custom non-advertised 2560x1440@120 was not rewritten to a CVT modeline"
hasnt "$conf" 'eDP-1,2560x1440@120' "the non-advertised WxH@rate mode was written verbatim (Hyprland would ignore it)"
has "$conf" 'monitor = DP-1,1920x1080@60,2560x0,1' "advertised 1920x1080@60 should pass through unchanged"
grep 'monitor = DP-1,' "$conf" | grep -q 'modeline' && fail "advertised mode was needlessly converted to a modeline" || true
jq -e '.monitors[] | select(.output=="eDP-1") | .mode | startswith("modeline ")' "$tmp/custom-applied.json" >/dev/null \
  || fail "applied layout did not persist the modeline"
if reads_hyprlang; then
  printf 'source = %s\n' "$conf" >"$tmp/verify.conf"
  Hyprland --verify-config -c "$tmp/verify.conf" 2>&1 | grep -q 'config ok' || fail "Hyprland rejects a modeline rule"
fi

echo "monitor-custom-mode: all checks passed"

# --- autoscale at login is opt-in: nothing is written until it is switched on ---
flag="$tmp/autoscale-flag"
export TOREN_MONITOR_AUTOSCALE_FLAG="$flag"
rm -f "$conf"
TOREN_MONITOR_JSON="$tmp/both.json" "$mon" autoscale --at-login >/dev/null 2>&1
[[ ! -e $conf ]] || fail "autoscale wrote monitors-auto.conf at login without being switched on"
[[ "$("$mon" autoscale status)" == off ]] || fail "autoscale at login is not off by default"
"$mon" autoscale on >/dev/null
TOREN_MONITOR_JSON="$tmp/both.json" "$mon" autoscale --at-login >/dev/null 2>&1
[[ -e $conf ]] || fail "autoscale did not run at login after being switched on"
"$mon" autoscale off >/dev/null
[[ "$("$mon" autoscale status)" == off ]] || fail "autoscale off did not switch it off"

echo "monitor-autoscale-optin: all checks passed"

# --- Lua twin: generated beside monitors-auto.conf, safe against disabling the
# last screen when an external output is absent, and valid Lua. ----------------
lua_conf="$tmp/monitors-auto.lua"
(
  # shellcheck source=toren-monitor
  source "$mon"
  [[ "$(monitor_rule_lua ' DP-1 , 1920x1080@60 , 0x0 , 1 , transform , 2 , mirror , eDP-1 ')" \
     == 'hl.monitor({ output = "DP-1", mode = "1920x1080@60", position = "0x0", scale = "1", transform = 2, mirror = "eDP-1", disabled = false })' ]] \
    || fail "monitor_rule_lua did not trim spaces around fields"
  [[ "$(monitor_rule_lua ' DP-3 , disable ')" == 'hl.monitor({ output = "DP-3", disabled = true })' ]] \
    || fail "monitor_rule_lua did not handle a spaced disable rule"
  [[ -z "$(monitor_rule_lua 'DP-"1",disable')" ]] || fail "monitor_rule_lua accepted a quote"
  [[ -z "$(monitor_rule_lua 'DP-\1,disable')" ]] || fail "monitor_rule_lua accepted a backslash"
  [[ -z "$(monitor_rule_lua $'DP-1\n,disable')" ]] || fail "monitor_rule_lua accepted a newline"
  [[ -z "$(monitor_rule_lua ',preferred,auto,1')" ]] || fail "monitor_rule_lua emitted a catch-all"
)

rm -f "$lua_conf"
TOREN_MONITOR_JSON="$tmp/both.json" "$mon" persist >/dev/null
[[ -f $lua_conf ]] || fail "persist did not write monitors-auto.lua"
has "$lua_conf" 'mode = "highrr"' "persist did not write the highrr mode to monitors-auto.lua"
hasnt "$lua_conf" 'output = ""' "persist wrote the empty-name catch-all to monitors-auto.lua"

drm="$tmp/drm"
mkdir -p "$drm/card0-HDMI-A-1" "$drm/card1-eDP-1"
printf 'disconnected\n' >"$drm/card0-HDMI-A-1/status"
printf 'connected\n' >"$drm/card1-eDP-1/status"

lua_hub='[
  {"id":"A|B|1","output":"DP-1","mode":"3840x2160@60","position":"0x0","scale":1,"transform":1,"vrr":1,"mirror":"none","cm":"hdr","sdrbrightness":1.3,"disabled":false},
  {"id":"A|B|2","output":"DP-2","mode":"1920x1080@60","position":"2160x0","scale":1.5,"transform":0,"vrr":0,"mirror":"DP-1","disabled":false},
  {"id":"A|B|3","output":"DP-3","disabled":true},
  {"id":"A|B|4","output":"DP-4\"bad\"","mode":"1920x1080@60","position":"0x0","scale":1,"disabled":false}
]'
rm -f "$lua_conf"
TOREN_MONITOR_CVT=/nonexistent TOREN_MONITOR_JSON="$tmp/both.json" \
  TOREN_MONITOR_DRM_DIR="$drm" "$mon" apply "$lua_hub" >/dev/null
[[ -f $lua_conf ]] || fail "apply did not write monitors-auto.lua"
has "$lua_conf" 'Managed by toren-monitor' "monitors-auto.lua lacks header comment"
has "$lua_conf" 'hl.monitor({ output = "DP-1", mode = "3840x2160@60", position = "0x0", scale = "1", transform = 1, vrr = 1, bitdepth = 10, cm = "hdr", sdrbrightness = 1.3, mirror = "", disabled = false })' \
  "monitors-auto.lua lost mode, position, scale, transform or HDR fields"
has "$lua_conf" 'hl.monitor({ output = "DP-2", mode = "1920x1080@60", position = "2160x0", scale = "1.5", mirror = "DP-1", bitdepth = 8, cm = "srgb", sdrbrightness = 1, transform = 0, disabled = false })' \
  "monitors-auto.lua lost mirror or scale"
has "$lua_conf" 'hl.env("GDK_SCALE", "1")' "monitors-auto.lua is missing GDK_SCALE"
hasnt "$lua_conf" 'output = ""' "monitors-auto.lua must not include the empty-name catch-all"
hasnt "$lua_conf" 'DP-4' "an output name with quotes got into monitors-auto.lua"

# If no output in the layout is enabled, no disabled rule may be written at all.
only_off='[{"id":"A|B|9","output":"eDP-1","disabled":true}]'
TOREN_MONITOR_CVT=/nonexistent TOREN_MONITOR_JSON="$tmp/absent.json" \
  TOREN_MONITOR_DRM_DIR="$drm" "$mon" apply "$only_off" >/dev/null
hasnt "$lua_conf" 'disabled = true' \
  "a layout with no enabled output must not write any disabled rule"
has "$lua_conf" 'hl.env("GDK_SCALE", "1")' "monitors-auto.lua is missing GDK_SCALE when all outputs are disabled"

# Black screen safety: a disabled panel rule only runs when another enabled
# output from the layout is attached.
panel_off='[
  {"id":"A|P|1","output":"eDP-1","disabled":true},
  {"id":"L|T|1","output":"HDMI-A-1","mode":"1920x1080@60","position":"0x0","scale":1,"disabled":false}
]'
TOREN_MONITOR_CVT=/nonexistent TOREN_MONITOR_JSON="$tmp/both.json" \
  TOREN_MONITOR_DRM_DIR="$drm" "$mon" apply "$panel_off" >/dev/null
has "$lua_conf" 'hl.monitor({ output = "eDP-1", disabled = true })' \
  "disabled panel rule was omitted even though HDMI-A-1 is enabled in the layout"

lua_bin=""
for cand in lua luajit lua5.4; do
  if command -v "$cand" >/dev/null 2>&1; then
    lua_bin="$cand"
    break
  fi
done
if [[ -n $lua_bin ]]; then
  cat >"$tmp/run-lua.lua" <<'LUA'
local path = arg[1]
local monitors = {}
local envs = {}
hl = {
    monitor = function(t)
        table.insert(monitors, t)
    end,
    env = function(k, v)
        envs[k] = v
    end,
}
assert(loadfile(path))()
for _, m in ipairs(monitors) do
    print("MON:" .. tostring(m.output) .. ":" .. tostring(m.disabled == true))
end
if envs.GDK_SCALE then
    print("ENV:GDK_SCALE=" .. tostring(envs.GDK_SCALE))
end
LUA
  out_off="$("$lua_bin" "$tmp/run-lua.lua" "$lua_conf")"
  printf '%s\n' "$out_off" | grep -qF 'MON:HDMI-A-1:false' \
    || fail "generated Lua did not apply HDMI-A-1: $out_off"
  printf '%s\n' "$out_off" | grep -qF 'MON:eDP-1:true' \
    && fail "disabled panel rule ran without HDMI-A-1 connected: $out_off" || true
  printf '%s\n' "$out_off" | grep -qF 'ENV:GDK_SCALE=1' \
    || fail "generated Lua did not set GDK_SCALE: $out_off"

  printf 'connected\n' >"$drm/card0-HDMI-A-1/status"
  out_on="$("$lua_bin" "$tmp/run-lua.lua" "$lua_conf")"
  printf '%s\n' "$out_on" | grep -qF 'MON:eDP-1:true' \
    || fail "disabled panel rule did not run with HDMI-A-1 connected: $out_on"

  TOREN_MONITOR_CVT=/nonexistent TOREN_MONITOR_JSON="$tmp/both.json" \
    TOREN_MONITOR_DRM_DIR="$drm" "$mon" apply "$lua_hub" >/dev/null
  "$lua_bin" "$tmp/run-lua.lua" "$lua_conf" >/dev/null \
    || fail "generated monitors-auto.lua failed to load with $lua_bin"
else
  echo "monitor-lua: skipped Lua runtime check (no lua, luajit, or lua5.4 found)"
fi

echo "monitor-lua: all checks passed"
