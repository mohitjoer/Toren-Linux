-- Toren's compositor configuration for Hyprland 0.57 (Lua).
--
-- Installed at /usr/share/toren/hyprland/hyprland.lua and loaded by the
-- session with `Hyprland -c`. Relative sources resolve against this file's
-- directory. The order is: environment, monitors, input, look, binds,
-- rules, autostart, then the files the user and the Hub own, so the last word
-- is always the user's.

local configDir = debug.getinfo(1, "S").source:match("@?(.*)/") or "/usr/share/toren/hyprland"
local function load_part(name)
    local p = configDir .. "/" .. name .. ".lua"
    local f = io.open(p, "r")
    if f then
        f:close()
        dofile(p)
    else
        pcall(require, name)
    end
end

load_part("env")
load_part("monitors")
load_part("input")
load_part("misc")
load_part("decoration")
load_part("animations")
load_part("binds")
load_part("resize")
load_part("lid")
load_part("window-rules")
load_part("layer-rules")
load_part("autostart")

-- The session's anchor. The compositor is up by the time this runs, which is
-- the first moment the display exists, and toren-activate puts the
-- compositor's environment into the user manager before starting the target that
-- pulls in the portal dispatcher and the shell.
hl.on("hyprland.start", function()
    hl.exec_cmd("/usr/share/toren/session/toren-activate")
end)

-- State that belongs to the user and to the tools, in this order; the last
-- file wins. They live in ~/.config/toren/hyprland/.
local home = os.getenv("HOME") or ""
local userDir = home .. "/.config/toren/hyprland/"
local function safe_source(file)
    local p = userDir .. file
    local f = io.open(p, "r")
    if f then
        f:close()
        pcall(dofile, p)
    end
end

-- settings.lua and user.lua set these to change the swipes (below); cleared first
-- so a reload that keeps the Lua state does not keep an old choice.
TOREN_WORKSPACE_SWIPE = nil
TOREN_WORKSPACE_SWIPE_FINGERS = nil
TOREN_LAUNCHER_SWIPE = nil

safe_source("shell.lua")
safe_source("monitors-auto.lua")
safe_source("monitors-user.lua")
safe_source("settings.lua")
-- Rounded corners off (decoration.lua) wins over the radius picked in Settings.
if TOREN_ROUNDED and not TOREN_ROUNDED() then
    hl.config({ decoration = { rounding = 0 } })
end
safe_source("layouts.lua") -- per-workspace layouts (toren layout)
safe_source("rebinds.lua")
safe_source("toren.lua")
safe_source("user.lua")
safe_source("vm-perf.lua")

-- Swipe between workspaces. Added after the user's files: the settings window
-- (Input page) turns it off with TOREN_WORKSPACE_SWIPE = false or changes the
-- fingers with TOREN_WORKSPACE_SWIPE_FINGERS in settings.lua.
if TOREN_WORKSPACE_SWIPE ~= false then
    hl.gesture({ fingers = TOREN_WORKSPACE_SWIPE_FINGERS or 3, direction = "horizontal", action = "workspace" })
end

-- Three fingers up: the launcher, like Super+Space; down closes it. With
-- the launcher closed, down opens the assistant and closes it again, like
-- Super+Z. TOREN_LAUNCHER_SWIPE = false in user.lua turns both swipes off, to
-- use them for something else.
if TOREN_LAUNCHER_SWIPE ~= false then
    hl.gesture({
        fingers = 3,
        direction = "up",
        action = function()
            hl.exec_cmd("toren ipc call toren togglePopover launcher")
        end,
    })
    hl.gesture({
        fingers = 3,
        direction = "down",
        action = function()
            if #hl.get_layers({ namespace = "quickshell:overview" }) > 0 then
                hl.exec_cmd("toren ipc call search close")
            else
                hl.exec_cmd("toren-assistant")
            end
        end,
    })
end
