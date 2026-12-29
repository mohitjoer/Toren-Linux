#!/usr/bin/env bash

QUICKSHELL_CONFIG_NAME="ii"
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
CONFIG_DIR="$XDG_CONFIG_HOME/quickshell/$QUICKSHELL_CONFIG_NAME"
CACHE_DIR="$XDG_CACHE_HOME/quickshell"
STATE_DIR="$XDG_STATE_HOME/quickshell"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

term_alpha=100 # Set this to < 100 make all your terminals transparent
if [ ! -d "$STATE_DIR"/user/generated ]; then
  mkdir -p "$STATE_DIR"/user/generated
fi
cd "$CONFIG_DIR" 2>/dev/null || true

# Without the Python generator (TOREN_DESKTOP_VENV), the wallpaper's colours are in
# colors.json only. Take them from there each time, or the terminals keep old ones.
# term0-term15 are the choice apply_ghostty makes below.
if [ -z "${TOREN_DESKTOP_VENV:-}" ] || [ ! -s "$STATE_DIR/user/generated/material_colors.scss" ]; then
  json_src=""
  if [ -s "$STATE_DIR/user/generated/colors.json" ]; then
    json_src="$STATE_DIR/user/generated/colors.json"
  elif [ -s "$XDG_CACHE_HOME/toren/colors.json" ]; then
    json_src="$XDG_CACHE_HOME/toren/colors.json"
  fi
  if [ -n "$json_src" ] && command -v jq >/dev/null 2>&1; then
    scss="$STATE_DIR/user/generated/material_colors.scss"
    jq -r '. as $c
      | ["surface_container_high","error","primary","tertiary","secondary","primary_fixed","secondary_fixed",
         "on_surface_variant","outline","error","primary_fixed","tertiary_fixed","secondary_fixed",
         "primary_fixed_dim","outline","on_surface"] as $term
      | [to_entries[] | select(.value | type == "string")]
        + [range(16) | {key: "term\(.)", value: ($c[$term[.]] // empty)}]
      | .[] | "$\(.key): \(.value);"' "$json_src" > "$scss.new" 2>/dev/null \
      && [ -s "$scss.new" ] && mv -f "$scss.new" "$scss" || rm -f "$scss.new"
  fi
fi

colornames=''
colorstrings=''
colorlist=()
colorvalues=()

if [ -s "$STATE_DIR/user/generated/material_colors.scss" ]; then
  colornames=$(cat "$STATE_DIR/user/generated/material_colors.scss" | cut -d: -f1)
  colorstrings=$(cat "$STATE_DIR/user/generated/material_colors.scss" | cut -d: -f2 | cut -d ' ' -f2 | cut -d ";" -f1)
  IFS=$'\n'
  colorlist=($colornames)     # Array of color names
  colorvalues=($colorstrings) # Array of color values
fi

apply_ghostty() {
  local json_file=""
  if [ -s "$STATE_DIR/user/generated/colors.json" ]; then
    json_file="$STATE_DIR/user/generated/colors.json"
  elif [ -s "$XDG_CACHE_HOME/toren/colors.json" ]; then
    json_file="$XDG_CACHE_HOME/toren/colors.json"
  fi

  [ -z "$json_file" ] && return 0
  command -v jq >/dev/null 2>&1 || return 0

  local bg fg cursor cur_text sel_bg sel_fg p0 p1 p2 p3 p4 p5 p6 p7 p8 p9 p10 p11 p12 p13 p14 p15
  bg=$(jq -r '.background // "#0f0c07"' "$json_file")
  fg=$(jq -r '.on_surface // "#f3ede1"' "$json_file")
  cursor=$(jq -r '.primary // "#e2342a"' "$json_file")
  cur_text=$(jq -r '.on_primary // "#ffffff"' "$json_file")
  sel_bg=$(jq -r '.secondary_container // "#3b4460"' "$json_file")
  sel_fg=$(jq -r '.on_secondary_container // "#ffffff"' "$json_file")

  p0=$(jq -r '.surface_container_high // "#282a2f"' "$json_file")
  p1=$(jq -r '.error // "#ffb4ab"' "$json_file")
  p2=$(jq -r '.primary // "#b8c4ff"' "$json_file")
  p3=$(jq -r '.tertiary // "#e0af68"' "$json_file")
  p4=$(jq -r '.secondary // "#c3c5dd"' "$json_file")
  p5=$(jq -r '.primary_fixed // "#dfe0ff"' "$json_file")
  p6=$(jq -r '.secondary_fixed // "#e2e2f9"' "$json_file")
  p7=$(jq -r '.on_surface_variant // "#c6c6cf"' "$json_file")
  p8=$(jq -r '.outline // "#90909a"' "$json_file")
  p9=$(jq -r '.error // "#ffb4ab"' "$json_file")
  p10=$(jq -r '.primary_fixed // "#dfe0ff"' "$json_file")
  p11=$(jq -r '.tertiary_fixed // "#ffdcc1"' "$json_file")
  p12=$(jq -r '.secondary_fixed // "#e2e2f9"' "$json_file")
  p13=$(jq -r '.primary_fixed_dim // "#b8c4ff"' "$json_file")
  p14=$(jq -r '.outline // "#90909a"' "$json_file")
  p15=$(jq -r '.on_surface // "#e2e2e9"' "$json_file")

  mkdir -p "$XDG_CONFIG_HOME/toren/apps/ghostty" "$XDG_CONFIG_HOME/ghostty"
  cat >"$XDG_CONFIG_HOME/toren/apps/ghostty/colors" <<EOF
# Toren palette -> ghostty. Rendered by toren theme; do not edit.
background = $bg
foreground = $fg
cursor-color = $cursor
cursor-text = $cur_text
selection-background = $sel_bg
selection-foreground = $sel_fg
palette = 0=$p0
palette = 1=$p1
palette = 2=$p2
palette = 3=$p3
palette = 4=$p4
palette = 5=$p5
palette = 6=$p6
palette = 7=$p7
palette = 8=$p8
palette = 9=$p9
palette = 10=$p10
palette = 11=$p11
palette = 12=$p12
palette = 13=$p13
palette = 14=$p14
palette = 15=$p15
EOF

  cp "$XDG_CONFIG_HOME/toren/apps/ghostty/colors" "$XDG_CONFIG_HOME/ghostty/colors" 2>/dev/null || true

  # Broadcast live OSC sequences to active PTYs so open terminals retint immediately
  local osc_seq=""
  osc_seq+="\033]10;${fg}\007"
  osc_seq+="\033]11;${bg}\007"
  osc_seq+="\033]12;${cursor}\007"
  osc_seq+="\033]4;0;${p0}\007\033]4;1;${p1}\007\033]4;2;${p2}\007\033]4;3;${p3}\007"
  osc_seq+="\033]4;4;${p4}\007\033]4;5;${p5}\007\033]4;6;${p6}\007\033]4;7;${p7}\007"
  osc_seq+="\033]4;8;${p8}\007\033]4;9;${p9}\007\033]4;10;${p10}\007\033]4;11;${p11}\007"
  osc_seq+="\033]4;12;${p12}\007\033]4;13;${p13}\007\033]4;14;${p14}\007\033]4;15;${p15}\007"

  for file in /dev/pts/*; do
    if [[ $file =~ ^/dev/pts/[0-9]+$ ]]; then
      printf "%b" "$osc_seq" >"$file" 2>/dev/null & disown || true
    fi
  done

  # Ask Ghostty to reload its configuration, for the windows opened from now on.
  # SIGUSR2 is its reload signal from 1.2; an older one does not handle it, and the
  # signal ends it with every terminal in it. So send it only where it is caught.
  local pid caught
  for pid in $(pgrep -x ghostty); do
    caught=$(awk '/^SigCgt/ { print $2 }' "/proc/$pid/status" 2>/dev/null)
    if [ -n "$caught" ] && [ $(((0x$caught >> 11) & 1)) = 1 ]; then
      kill -USR2 "$pid" 2>/dev/null || true
    fi
  done
}

apply_kitty() {  
  # Check if terminal escape sequence template exists
  if [ ! -f "$SCRIPT_DIR/terminal/kitty-theme.conf" ]; then
    return
  fi
  # Copy template
  mkdir -p "$STATE_DIR"/user/generated/terminal
  cp "$SCRIPT_DIR/terminal/kitty-theme.conf" "$STATE_DIR"/user/generated/terminal/kitty-theme.conf
  # Apply colors
  for i in "${!colorlist[@]}"; do
    sed -i "s/${colorlist[$i]} #/${colorvalues[$i]#\#}/g" "$STATE_DIR"/user/generated/terminal/kitty-theme.conf 2>/dev/null || true
  done

  # Reload
  if pgrep -f kitty >/dev/null 2>&1; then
    kill -SIGUSR1 $(pidof kitty) 2>/dev/null || true
  fi
}

apply_anyterm() {
  # Check if terminal escape sequence template exists
  if [ ! -f "$SCRIPT_DIR/terminal/sequences.txt" ]; then
    return
  fi
  # Copy template
  mkdir -p "$STATE_DIR"/user/generated/terminal
  cp "$SCRIPT_DIR/terminal/sequences.txt" "$STATE_DIR"/user/generated/terminal/sequences.txt
  # Apply colors
  for i in "${!colorlist[@]}"; do
    sed -i "s/${colorlist[$i]} #/${colorvalues[$i]#\#}/g" "$STATE_DIR"/user/generated/terminal/sequences.txt 2>/dev/null || true
  done

  sed -i "s/\$alpha/$term_alpha/g" "$STATE_DIR/user/generated/terminal/sequences.txt" 2>/dev/null || true

  for file in /dev/pts/*; do
    if [[ $file =~ ^/dev/pts/[0-9]+$ ]]; then
      {
      cat "$STATE_DIR"/user/generated/terminal/sequences.txt >"$file"
      } & disown || true
    fi
  done
}

apply_term() {
  apply_ghostty &
  apply_anyterm &
  apply_kitty &
}

# The palette the wallpaper gave, or nothing when there is none yet.
palette_file() {
  local f
  for f in "$STATE_DIR/user/generated/colors.json" "$XDG_CACHE_HOME/toren/colors.json"; do
    [ -s "$f" ] && { printf '%s\n' "$f"; return 0; }
  done
  return 1
}

# Fill a Toren template ({{colors.NAME.default.hex}}) from the palette into $2.
# Fails, writing nothing, when a colour is missing. The base16 names are the
# daemon's (matugen_base16 in shell-p2b-core).
render_template() {
  local name="$1" out="$2" json dir script
  json=$(palette_file) || return 1
  for dir in "$XDG_CONFIG_HOME/toren/shell/matugen/templates" /usr/share/toren/shell/matugen/templates; do
    [ -f "$dir/$name" ] && break
  done
  [ -f "$dir/$name" ] || return 1
  script=$(jq -r '
    . + { background: (.surface // .background), foreground: .on_surface,
          color0: (.surface // .background), color4: .secondary, color5: .primary,
          color8: .outline, color15: .on_surface }
    | to_entries[] | select(.value | type == "string" and startswith("#"))
    | "s/{{ *colors\\.\(.key)\\.default\\.hex *}}/\(.value)/g",
      "s/{{ *colors\\.\(.key)_argb\\.default\\.hex *}}/#ff\(.value[1:])/g"' "$json") || return 1
  mkdir -p "$(dirname "$out")"
  sed -e "$script" "$dir/$name" >"$out.tmp" || { rm -f "$out.tmp"; return 1; }
  if [ ! -s "$out.tmp" ] || grep -q '{{' "$out.tmp"; then
    rm -f "$out.tmp"
    return 1
  fi
  mv "$out.tmp" "$out"
}

# The copy of the palette the Hub, the plugins and the daemon read.
sync_palette() {
  local json_file="$STATE_DIR/user/generated/colors.json" out="$XDG_CACHE_HOME/toren/colors.json"
  [ -s "$json_file" ] || return 0
  # Sync to ~/.cache/toren/colors.json with Material roles + Scheme.qml aliases + camelCase aliases
  mkdir -p "$XDG_CACHE_HOME/toren"
  jq '. + {
    "color1": (.error // "#f7768e"),
    "color2": (.primary // "#9ece6a"),
    "color3": (.tertiary // "#e0af68"),
    "color4": (.secondary // "#7aa2f7"),
    "color5": (.primary_fixed // "#bb9af7"),
    "color6": (.secondary_fixed // "#7dcfff"),
    "onSurface": (.on_surface // .onSurface),
    "onSurfaceVariant": (.on_surface_variant // .onSurfaceVariant),
    "surfaceContainerLow": (.surface_container_low // .surfaceContainerLow),
    "surfaceContainer": (.surface_container // .surfaceContainer),
    "surfaceContainerHigh": (.surface_container_high // .surfaceContainerHigh),
    "surfaceContainerHighest": (.surface_container_highest // .surfaceContainerHighest),
    "surfaceContainerLowest": (.surface_container_lowest // .surfaceContainerLowest),
    "surfaceVariant": (.surface_variant // .surfaceVariant),
    "surfaceTint": (.surface_tint // .surfaceTint),
    "inverseSurface": (.inverse_surface // .inverseSurface),
    "inverseOnSurface": (.inverse_on_surface // .inverseOnSurface),
    "primaryContainer": (.primary_container // .primaryContainer),
    "secondaryContainer": (.secondary_container // .secondaryContainer),
    "tertiaryContainer": (.tertiary_container // .tertiaryContainer),
    "errorContainer": (.error_container // .errorContainer),
    "outlineVariant": (.outline_variant // .outlineVariant)
  }' "$json_file" > "$out.tmp" 2>/dev/null || { rm -f "$out.tmp"; return 0; }
  # The desktop watches this file, so leave it alone when nothing changed.
  if cmp -s "$out.tmp" "$out"; then rm -f "$out.tmp"; else mv "$out.tmp" "$out"; fi
}

# btop, on its next start. A theme the user wrote is left alone.
apply_btop() {
  local out="$XDG_CONFIG_HOME/btop/themes/toren.theme"
  if [ -e "$out" ] && ! head -c 512 "$out" | grep -q 'Rendered by toren theme'; then
    return 0
  fi
  render_template btop.theme "$out"
}

# Qt apps, through qt6ct. A colour file the user wrote is left alone.
apply_qt() {
  local out="$XDG_CONFIG_HOME/qt6ct/colors/toren.conf"
  if [ -e "$out" ] && ! head -c 512 "$out" | grep -q 'Rendered by toren theme'; then
    return 0
  fi
  render_template qt6ct-colors.conf "$out"
}

# KDE apps read kdeglobals. Only its colour groups are replaced; the rest is the
# user's.
apply_kde() {
  local colors="$XDG_CACHE_HOME/toren/kdeglobals-colors.conf" globals="$XDG_CONFIG_HOME/kdeglobals"
  render_template kdeglobals-colors.conf "$colors" || return 0
  {
    if [ -f "$globals" ]; then
      awk '
        /^\[/ { skip = ($0 ~ /^\[(Colors:|ColorEffects:|WM\])/); general = ($0 == "[General]") }
        skip { next }
        general && /^ColorScheme=/ { print "ColorScheme=Toren"; next }
        { print }' "$globals"
      echo
    fi
    cat "$colors"
  } | cat -s >"$globals.tmp" && mv "$globals.tmp" "$globals"
  # Tell running KDE apps that the palette changed.
  if command -v dbus-send >/dev/null 2>&1; then
    dbus-send --session --type=signal /KGlobalSettings org.kde.KGlobalSettings.notifyChange int32:0 int32:0 2>/dev/null || true
  fi
}

# Window borders. hyprland/decoration.lua reads the same palette when the config
# loads; this recolours the running session. A border set in the user's own files wins.
apply_borders() {
  local json primary secondary inactive
  command -v hyprctl >/dev/null 2>&1 || return 0
  grep -qsE 'active_border' "$XDG_CONFIG_HOME"/toren/hyprland/{settings,user}.lua \
    "$XDG_CONFIG_HOME"/toren/user_edits/hyprland/{settings,user}.lua && return 0
  json=$(palette_file) || return 0
  primary=$(jq -r '.primary // empty' "$json")
  secondary=$(jq -r '.secondary // empty' "$json")
  inactive=$(jq -r '.outline_variant // empty' "$json")
  [ -n "$primary" ] && [ -n "$secondary" ] && [ -n "$inactive" ] || return 0
  hyprctl eval "hl.config({ general = { col = { active_border = { colors = { \"rgba(${primary#\#}ee)\", \"rgba(${secondary#\#}66)\" }, angle = 45 }, inactive_border = \"rgba(${inactive#\#}88)\" } } })" >/dev/null 2>&1 || true
}

# toren-shell's daemon repaints these files with its own scheme when it starts and
# when the wallpaper changes. The desktop calls this with --settle after such a
# repaint: true when every file and the border still carry the desktop's palette.
settled() {
  local json primary f
  json=$(palette_file) || return 0
  primary=$(jq -r '.primary // empty' "$json")
  [ -n "$primary" ] || return 0
  for f in "$XDG_CACHE_HOME/toren/colors.json" "$XDG_CONFIG_HOME/btop/themes/toren.theme" \
    "$XDG_CONFIG_HOME/ghostty/colors" "$XDG_CONFIG_HOME/toren/apps/ghostty/colors" \
    "$XDG_CONFIG_HOME/qt6ct/colors/toren.conf" "$XDG_CONFIG_HOME/kdeglobals"; do
    [ ! -f "$f" ] || grep -qi "${primary#\#}" "$f" || return 1
  done
  ! command -v hyprctl >/dev/null 2>&1 ||
    hyprctl getoption general:col.active_border 2>/dev/null | grep -qi "${primary#\#}"
}

if [ "${1:-}" = "--settle" ]; then
  command -v jq >/dev/null 2>&1 || exit 0
  # A fixed theme picked in the Hub owns the palette; so does theming turned off.
  [ "$(jq -r '.followWallpaper' "$XDG_CONFIG_HOME/toren/theme.json" 2>/dev/null)" != "false" ] || exit 0
  [ "$(jq -r '.appearance.wallpaperTheming.enableAppsAndShell' "$XDG_CONFIG_HOME/toren/desktop/config.json" 2>/dev/null)" != "false" ] || exit 0
  settled && exit 0
fi

# Check if terminal theming is enabled in config
CONFIG_FILE="$XDG_CONFIG_HOME/toren/desktop/config.json"
if [ -f "$CONFIG_FILE" ]; then
  enable_terminal=$(jq -r '.appearance.wallpaperTheming.enableTerminal' "$CONFIG_FILE" 2>/dev/null || echo "true")
  if [ "$enable_terminal" = "true" ]; then
    apply_term &
  fi
else
  apply_term &
fi

if command -v jq >/dev/null 2>&1; then
  sync_palette
  apply_borders &
  apply_btop &
  if [ "$(jq -r '.appearance.wallpaperTheming.enableQtApps' "$CONFIG_FILE" 2>/dev/null)" != "false" ]; then
    apply_qt &
    apply_kde &
  fi
fi
