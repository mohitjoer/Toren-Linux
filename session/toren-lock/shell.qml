import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam

// Toren's portable lock screen: one still picture, one password field, PAM.
//
// Start it inside a Wayland session with:
//
//     quickshell -p /usr/share/toren/session/toren-lock/shell.qml
//
// The surface is the same static-wallpaper lock the Toren desktop draws. The
// picture is a file named by TOREN_LOCK_WALLPAPER, the still pinned in
// Settings (lock.wallpaper), the desktop's own wallpaper setting
// (background.wallpaperPath, or its recorded still when that is a clip), the
// current/background link, or the picture the package ships, in that order.
// Nothing here animates the background.
ShellRoot {
    id: root

    readonly property string defaultWallpaper: "/usr/share/toren/backgrounds/forest.png"
    property string wallpaper: defaultWallpaper
    property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME") || ""
    property string message: ""
    property bool failed: false
    property bool busy: false
    property bool locked: true
    property string password: ""
    property bool canSuspend: true
    property string fullName: ""
    property string face: ""
    property string accent: ""
    property string timeFormat: ""
    property int battery: -1
    property bool charging: false

    function submit(password) {
        if (busy)
            return
        root.password = password
        busy = true
        failed = false
        message = "";
        pam.start();
    }

    function power(action) {
        if (action !== "suspend" && action !== "reboot" && action !== "poweroff")
            return;
        Quickshell.execDetached(["loginctl", action]);
    }

    // The screensaver. Nothing outside the lock can be drawn above it, so the
    // lock draws the curtain itself. The desktop holds the lights down, and has
    // a curtain of its own that would be left behind after unlocking, so it is
    // told when this one ends.
    property bool screensaver: false
    // Until the desktop has said whether its screensaver was already up, the
    // lock stays black instead of showing itself for a moment first.
    property bool asking: true

    function endScreensaver() {
        if (!screensaver)
            return;
        screensaver = false;
        Quickshell.execDetached(["toren", "ipc", "call", "screensaver", "dismiss"]);
    }

    onLockedChanged: if (!locked) endScreensaver()

    Process {
        running: true
        command: ["sh", "-c", "toren ipc call screensaver state 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() === "on")
                    root.screensaver = true;
                root.asking = false;
            }
        }
    }

    // A desktop that hangs must not keep the password field away.
    Timer {
        interval: 700
        running: root.asking
        onTriggered: root.asking = false
    }

    IpcHandler {
        target: "screensaver"

        // The same words as the desktop's; toren-cmd-screensaver calls both.
        function start(): string {
            if (root.locked)
                root.screensaver = true;
            return "started";
        }
        function dismiss(): void {
            root.endScreensaver();
        }
        function state(): string {
            return root.screensaver ? "on" : "off";
        }
    }

    // The wallpaper is resolved by a shell snippet rather than in QML: readlink
    // and the desktop's config are easier to get right there, and the result is
    // one plain path.
    Process {
        id: wallpaperProc
        running: true
        command: ["sh", "-c",
            "if [ -n \"${TOREN_LOCK_WALLPAPER:-}\" ] && [ -r \"$TOREN_LOCK_WALLPAPER\" ]; then printf '%s' \"$TOREN_LOCK_WALLPAPER\"; exit 0; fi\n"
            + "config=${XDG_CONFIG_HOME:-$HOME/.config}/toren/desktop/config.json\n"
            + "bg=\n"
            + "thumb=\n"
            // Settings -> Lockscreen -> Lock screen wallpaper: a pinned still
            // (lock.wallpaper.mode custom, lock.wallpaper.path) wins over the
            // desktop's picture. jq ships with Toren; without it the lock
            // custom choice is skipped and the desktop fields still resolve.
            + "if [ -r \"$config\" ]; then\n"
            + "  if command -v jq >/dev/null 2>&1; then\n"
            + "    bg=$(jq -r '.background.wallpaperPath // empty' \"$config\" 2>/dev/null || true)\n"
            + "    thumb=$(jq -r '.background.thumbnailPath // empty' \"$config\" 2>/dev/null || true)\n"
            + "    if [ \"$(jq -r '.lock.wallpaper.mode // empty' \"$config\" 2>/dev/null || true)\" = custom ]; then\n"
            + "      c=$(jq -r '.lock.wallpaper.path // empty' \"$config\" 2>/dev/null || true)\n"
            + "      if [ -n \"$c\" ] && [ -r \"$c\" ]; then printf '%s' \"$c\"; exit 0; fi\n"
            + "    fi\n"
            + "  else\n"
            + "    bg=$(sed -n 's/.*\"wallpaperPath\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p' \"$config\" 2>/dev/null | head -n 1)\n"
            + "    thumb=$(sed -n 's/.*\"thumbnailPath\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p' \"$config\" 2>/dev/null | head -n 1)\n"
            + "  fi\n"
            + "fi\n"
            // The desktop shell draws background.wallpaperPath; a clip uses
            // its recorded thumbnail so the lock stays one still frame.
            + "case \"$bg\" in\n"
            + "  *.mp4|*.webm|*.mkv|*.avi|*.mov|*.m4v|*.MP4|*.WEBM|*.MKV|*.AVI|*.MOV|*.M4V)\n"
            + "    if [ -n \"$thumb\" ] && [ -r \"$thumb\" ]; then printf '%s' \"$thumb\"; exit 0; fi ;;\n"
            + "  *) if [ -r \"$bg\" ]; then printf '%s' \"$bg\"; exit 0; fi ;;\n"
            + "esac\n"
            // Older configs and desktops that only maintain the link.
            + "link=${XDG_CONFIG_HOME:-$HOME/.config}/toren/current/background\n"
            + "p=$(readlink -f \"$link\" 2>/dev/null || true)\n"
            + "if [ -n \"$p\" ] && [ -r \"$p\" ]; then\n"
            + "  case \"$p\" in\n"
            + "    *.mp4|*.webm|*.mkv|*.avi|*.mov|*.m4v|*.MP4|*.WEBM|*.MKV|*.AVI|*.MOV|*.M4V)\n"
            + "      if [ -n \"$thumb\" ] && [ -r \"$thumb\" ]; then printf '%s' \"$thumb\"; exit 0; fi ;;\n"
            + "    *) printf '%s' \"$p\"; exit 0 ;;\n"
            + "  esac\n"
            + "fi\n"
            + "printf '%s' /usr/share/toren/backgrounds/forest.png"]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = (text || "").trim();
                if (p !== "")
                    root.wallpaper = p;
            }
        }
    }

    // Who is signed in and how the desktop looks: the picture and name from
    // Settings -> Users, the clock's format and the colour from the wallpaper.
    // Each is one "key=value" line; what is missing keeps the surface's default.
    Process {
        running: true
        command: ["sh", "-c",
            "u=$(id -un)\n"
            + "for f in \"/var/lib/AccountsService/icons/$u\" \"$HOME/.face\" \"$HOME/.face.icon\"; do\n"
            + "  [ -r \"$f\" ] && { echo \"face=$f\"; break; }\n"
            + "done\n"
            + "echo \"name=$(getent passwd \"$u\" | cut -d: -f5 | cut -d, -f1)\"\n"
            + "command -v jq >/dev/null 2>&1 || exit 0\n"
            + "echo \"time=$(jq -r '.time.format // empty' \"${XDG_CONFIG_HOME:-$HOME/.config}/toren/desktop/config.json\" 2>/dev/null)\"\n"
            + "echo \"accent=$(jq -r '.primary_fixed // .primary // empty' \"${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/generated/colors.json\" 2>/dev/null)\""]
        stdout: StdioCollector {
            onStreamFinished: {
                (text || "").split("\n").forEach(function (line) {
                    var at = line.indexOf("="), value = line.slice(at + 1).trim();
                    if (at < 0 || value === "")
                        return;
                    switch (line.slice(0, at)) {
                    case "face": root.face = value; break;
                    case "name": root.fullName = value; break;
                    case "time": root.timeFormat = value; break;
                    case "accent": if (/^#[0-9a-f]{6}$/i.test(value)) root.accent = value; break;
                    }
                });
            }
        }
    }

    Process {
        id: batteryProc
        running: true
        command: ["sh", "-c", "for b in /sys/class/power_supply/BAT*; do [ -r \"$b/capacity\" ] && { cat \"$b/capacity\" \"$b/status\"; break; }; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                var said = (text || "").trim().split("\n"), level = parseInt(said[0], 10);
                root.battery = isNaN(level) ? -1 : Math.min(100, level);
                root.charging = said[1] === "Charging" || said[1] === "Full";
            }
        }
    }
    Timer {
        interval: 30000
        running: root.battery >= 0
        repeat: true
        onTriggered: batteryProc.running = true
    }

    // Suspend is offered only when the kernel names a state logind can enter.
    Process {
        id: suspendProc
        running: true
        command: ["cat", "/sys/power/state"]
        stdout: StdioCollector {
            onStreamFinished: root.canSuspend = /\b(mem|freeze)\b/.test(text || "")
        }
    }

    // Unlocking needs one frame for the compositor to drop the lock surface
    // before the process that owns it exits.
    Timer {
        id: quitTimer
        interval: 150
        running: false
        onTriggered: Qt.quit()
    }

    // Unlock the login keyring with the same password, as the desktop
    // shell's lock does. The script only exists on a Toren system, so the
    // command is a no-op elsewhere; the password travels in the environment,
    // never in the command string.
    Process {
        id: keyringProc

        function unlock(password) {
            exec({
                "environment": {
                    "UNLOCK_PASSWORD": password
                },
                "command": ["sh", "-c", "[ -x /usr/share/toren/shell-desktop/scripts/keyring/unlock.sh ] && exec /usr/share/toren/shell-desktop/scripts/keyring/unlock.sh"]
            });
        }
    }

    // A security key unlocks too, once `toren passkey add` has recorded one
    // and passkey sign-in is on. pam_u2f reads pam/u2f.conf next to this
    // file; with no key plugged in it gives up at once, so it is tried again
    // every few seconds while the screen stays locked.
    property bool passkeysOn: false

    Process {
        id: passkeyCheckProc
        running: true
        command: ["sh", "-c", "toren passkey status --json 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.passkeysOn = JSON.parse(text).lock === true;
                } catch (e) {
                    root.passkeysOn = false;
                }
                if (root.passkeysOn)
                    keyPam.start();
            }
        }
    }

    Timer {
        id: keyRetry
        interval: 2500
        onTriggered: if (root.passkeysOn && root.locked && !keyPam.active) keyPam.start()
    }

    PamContext {
        id: keyPam
        configDirectory: "pam"
        config: "u2f.conf"

        onPamMessage: {
            if (this.responseRequired) {
                // A key that asks for its PIN cannot be answered here.
                this.respond("");
                return;
            }
            if (!this.messageIsError && !root.busy)
                root.message = "Touch your security key, or enter your password";
        }

        onCompleted: result => {
            if (result === PamResult.Success) {
                root.locked = false;
                quitTimer.start();
                return;
            }
            if (root.message === "Touch your security key, or enter your password")
                root.message = "";
            if (root.locked)
                keyRetry.restart();
        }
    }

    PamContext {
        id: pam

        onPamMessage: {
            if (this.responseRequired)
                this.respond(root.password);
        }

        onCompleted: result => {
            root.busy = false;
            if (result === PamResult.Success) {
                keyringProc.unlock(root.password);
                keyRetry.stop();
                if (keyPam.active)
                    keyPam.abort();
                root.locked = false;
                quitTimer.start();
                return;
            }
            root.failed = true;
            root.message = "Incorrect password";
            root.password = "";
        }
    }

    WlSessionLock {
        id: sessionLock
        locked: root.locked
        surface: Component {
            WlSessionLockSurface {
                color: "#000000"
                LockSurface {
                    id: surface
                    anchors.fill: parent
                    wallpaper: root.wallpaper
                    userName: root.fullName || root.userName
                    face: root.face
                    accent: root.accent || "#ffffff"
                    timeFormat: root.timeFormat || "hh:mm"
                    battery: root.battery
                    charging: root.charging
                    message: root.message
                    failed: root.failed
                    busy: root.busy
                    canSuspend: root.canSuspend
                    canReboot: true
                    canPowerOff: true
                    onUnlockRequested: function (password) { root.submit(password) }
                    onPowerRequested: function (action) { root.power(action) }
                }
                Rectangle {
                    anchors.fill: parent
                    color: "black"
                    visible: root.asking
                }
                Loader {
                    anchors.fill: parent
                    active: root.screensaver
                    sourceComponent: Curtain {
                        onDismissed: root.endScreensaver()
                    }
                    onActiveChanged: if (!active) surface.focusField()
                }
            }
        }
    }
}
