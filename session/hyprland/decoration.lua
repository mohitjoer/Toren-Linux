-- The borders take the wallpaper's palette, the file every other part of the
-- desktop reads; neutral greys until there is one.
local function palette()
    local home = os.getenv("HOME") or ""
    local state = os.getenv("XDG_STATE_HOME") or (home .. "/.local/state")
    local f = io.open(state .. "/quickshell/user/generated/colors.json", "r")
    local text = f and f:read("*a") or ""
    if f then
        f:close()
    end
    return function(role, fallback)
        return text:match('"' .. role .. '"%s*:%s*"#(%x%x%x%x%x%x)"') or fallback
    end
end
local color = palette()

-- Square unless Settings -> Appearance -> Style -> Rounded corners is on. The choice is
-- the file the GTK stylesheets import; no file means the default, square.
function TOREN_ROUNDED()
    local config = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
    local f = io.open(config .. "/gtk-4.0/toren-corners.css", "r")
    local text = f and f:read("*a") or "sharp-gtk"
    if f then
        f:close()
    end
    return not text:find("sharp-gtk", 1, true)
end

hl.config({
    general = {
        gaps_in = 6,
        gaps_out = 12,
        border_size = 1,
        layout = "dwindle",
        resize_on_border = true,
        allow_tearing = true,
        col = {
            active_border = { colors = { "rgba(" .. color("primary", "f2f2f2") .. "ee)", "rgba(" .. color("secondary", "8a8a8a") .. "66)" }, angle = 45 },
            inactive_border = "rgba(" .. color("outline_variant", "373737") .. "88)",
        },
    },
    dwindle = {
        preserve_split = true,
        force_split = 2,
        smart_split = false,
        smart_resizing = true,
    },
    master = {
        new_status = "master",
        new_on_top = true,
        mfact = 0.55,
        orientation = "left",
    },
    decoration = {
        rounding = TOREN_ROUNDED() and 12 or 0,
        rounding_power = 2,
        active_opacity = 0.98,
        inactive_opacity = 0.92,
        shadow = {
            enabled = true,
            range = 28,
            render_power = 3,
            color = "rgba(00000077)",
            color_inactive = "rgba(00000044)",
        },
        blur = {
            enabled = true,
            size = 8,
            passes = 3,
            vibrancy = 0.22,
            noise = 0.015,
            new_optimizations = true,
            ignore_opacity = true,
        },
    },
})

hl.exec_cmd("toren-perf-apply")
hl.exec_cmd([[n=$(grep -oE '"screenShader" *: *"[a-z]+"' "$HOME/.config/toren/shell.json" 2>/dev/null | grep -oE '[a-z]+"$' | tr -d '"'); [ -n "$n" ] && hyprctl eval 'hl.config({ decoration = { screen_shader = "/usr/share/toren/hyprland/shaders/'"$n"'.glsl" } })' >/dev/null]])
