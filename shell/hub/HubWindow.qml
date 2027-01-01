import QtQuick
import Quickshell
import qs.Ui.Singletons

// The window of Toren Settings (hub.qml): the title bar and the Hub under it. A normal floating window, not a layer-shell
// surface.
FloatingWindow {
    id: win

    readonly property string name: "Toren Settings"
    property alias hub: hubItem

    // The literal, not I18n.tr: the compositor's window rule matches this
    // exact title, and a translated one would not match.
    title: win.name
    // Toren Settings follows the workspace layout rule (tiled on tiling
    // workspaces, floated on floating workspaces). On floating workspaces
    // it asks for a comfortable window-sized proportion of the screen rather
    // than an edge-to-edge slab, while remaining freely resizable.
    // Guard on a positive width/height, not just a non-null screen: during a
    // monitor switch Quickshell hides/reshows the window and the screen object
    // briefly dangles -- still non-null, but reporting size 0. Unguarded, fitW/
    // fitH go negative and Quickshell forwards them to the compositor as
    // set_min_size/set_max_size, sizing the toplevel to ~0: invisible, no input
    // region (click-dead), while qs keeps running and pins the single-instance
    // lock so reopening no-ops.
    readonly property int barH: 33
    // The font picked in Appearance, or Inter, which Toren ships
    readonly property string face: (hubItem.committed.fontFamily || "Inter")
    readonly property int fitW: (win.screen && win.screen.width > 0) ? win.screen.width : 1200
    readonly property int fitH: (win.screen && win.screen.height > 0) ? (win.screen.height - barH) : 760
    implicitWidth: Math.max(Math.min(560, win.fitW), Math.min(1120, Math.round(win.fitW * 0.56)))
    implicitHeight: Math.max(Math.min(400, win.fitH), Math.min(860, Math.round(win.fitH * 0.76)))
    minimumSize: Qt.size(Math.min(560, win.fitW), Math.min(400, win.fitH))
    color: Tokens.paper

    // Honour this monitor's Interface scale (Displays page): scale the whole
    // settings UI via Tokens. The window fills its screen, so a smaller scale
    // packs the chrome tighter rather than leaving a margin.
    // The settings window's own look: rows in panels (Tokens.cards) and one
    // plain font throughout; only this process, not the shell.
    Binding { target: Tokens; property: "cards"; value: true }
    Binding { target: Tokens; property: "paperTrace"; value: hubItem.desktop.draft["appearance.extraBackgroundTint"] === false ? 0 : 0.01 }
    Binding { target: Tokens; property: "ui"; value: win.face }
    Binding { target: Tokens; property: "display"; value: win.face }
    // The window follows the Rounded corners setting, like the desktop: the
    // scaled radii (-1), or square throughout (0).
    readonly property int corners: hubItem.desktop.gtkRounded ? -1 : 0
    Binding { target: Tokens; property: "radiusOverride"; value: win.corners }
    Binding { target: Tokens; property: "radiusCardOverride"; value: win.corners }

    Binding {
        target: Tokens
        property: "uiScale"
        value: Tokens.uiScaleFor(win.screen && win.screen.name ? win.screen.name : "")
    }

    // The launcher guards against a second instance with a lock held for the
    // life of this process. The in-app dismissals (Escape, close button)
    // already route requestQuit(); closing the window through the compositor
    // (Super+Q) only hides it while qs keeps running, which would pin the
    // lock and make Super+, silently no-op until the orphan is killed. Quit
    // on every close so the lock always releases -- through requestQuit, so
    // unsaved live Bar Studio edits are walked back off the desktop first.
    onClosed: hubItem.requestQuit()

    // Close: a quiet X that turns red under the pointer.
    Rectangle {
        id: exitBtn
        z: 100
        anchors { right: parent.right; top: parent.top; margins: Tokens.px(12) }
        width: Tokens.px(28); height: width
        radius: Tokens.radius
        color: exitTap.pressed ? Qt.darker(Tokens.alert, 1.18)
            : (exitHover.hovered ? Tokens.alert : Tokens.tint5)
        Behavior on color { ColorAnimation { duration: Tokens.snap } }
        Accessible.role: Accessible.Button
        Accessible.name: I18n.tr("Exit")
        Text {
            anchors.centerIn: parent
            text: "close"
            color: Tokens.ink
            font.family: "Material Symbols Rounded"
            font.pixelSize: Tokens.px(18)
        }
        HoverHandler { id: exitHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: exitTap; onTapped: hubItem.requestQuit() }
    }
    Hub {
        id: hubItem
        anchors.fill: parent
        // Right-to-left languages (Arabic, Hebrew, Persian) mirror the whole
        // settings UI from here: Qt flips anchors, rows, layouts and text
        // alignment for every descendant, so this is the one place that has
        // to know, instead of every component. Live, like the language
        // itself, because I18n.rtl is a binding.
        LayoutMirroring.enabled: I18n.rtl
        LayoutMirroring.childrenInherit: true
    }
}
