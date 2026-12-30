hl.window_rule({
    match = { class = ".*" },
    suppress_event = "maximize",
})
hl.window_rule({
    match = {
        class = "^$",
        title = "^$",
        xwayland = true,
        float = true,
        fullscreen = false,
        pin = false,
    },
    no_focus = true,
})
hl.window_rule({
    match = { class = "(pavucontrol|nm-connection-editor|blueman-manager|org.kde.polkit-kde-authentication-agent-1|xdg-desktop-portal-gtk)" },
    float = true,
})
-- The file chooser asks for more than a small screen has, its buttons outside it.
hl.window_rule({
    match = { class = "xdg-desktop-portal-gtk" },
    size = "(monitor_w*0.61) (monitor_h*0.70)",
    center = true,
})
hl.window_rule({
    match = { class = "hyprpolkitagent" },
    float = true,
    center = true,
})
hl.window_rule({
    match = { title = "(Open File|Save File|Save As|Choose Files|Open Folder)" },
    float = true,
})
hl.window_rule({
    match = { class = "[Ss]potify" },
    float = true,
})
hl.window_rule({
    match = { class = "org.gnome.Nautilus" },
    float = true,
    size = "(monitor_w*0.78) (monitor_h*0.79)",
    center = true,
})
hl.window_rule({
    match = { class = "^([Tt]hunar)$" },
    float = true,
    size = "(monitor_w*0.78) (monitor_h*0.79)",
    center = true,
})
-- Toren Settings follows the active workspace layout rule (tile/scroll/master/monocle/float).
hl.window_rule({
    match = { title = "^(Toren Store)$" },
    float = true,
    center = true,
})
hl.window_rule({
    match = { class = "toren-store" },
    float = true,
    center = true,
})
hl.window_rule({
    match = { class = "looking-glass-client" },
    float = true,
    size = "(monitor_w*0.83) (monitor_h*0.83)",
    center = true,
})
hl.window_rule({
    match = { class = "[Qq]emu" },
    float = true,
    size = "(monitor_w*0.67) (monitor_h*0.74)",
    center = true,
})
hl.window_rule({
    match = { title = "^(Welcome to Toren)$" },
    float = true,
    size = "1140 720",
    center = true,
})
hl.window_rule({
    match = { title = "^(Toren Linux Installer)$" },
    float = true,
    size = "1140 720",
    center = true,
})
hl.window_rule({
    match = { class = "^(steam|steam_app_.*|gamescope)$" },
    no_blur = true,
    no_shadow = true,
    opaque = true,
    idle_inhibit = "fullscreen",
    immediate = true,
})
hl.window_rule({
    match = { class = "^$", title = "^(.*is sharing.*)$" },
    workspace = "special:sharebar silent",
    no_focus = true,
})
hl.window_rule({
    match = { class = "^([Ss]picy|[Rr]emote-viewer)$" },
    float = true,
    center = true,
})
