pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.toren

// Super+Tab: every workspace in use, each drawn as its whole screen with its
// windows live where they sit, laid out in a grid that fits the screen.
// It opens on the next workspace; each Super+Tab (or arrow) moves along,
// letting go of Super goes there, and Enter or a click does too. Escape
// closes it and stays put. Dragging a window onto another tile moves it there,
// and the last tile is a new workspace: click it, press N, or drop a window on
// it. Alt+Tab (WindowSwitcher) is the window switcher.
PanelWindow {
    id: switcher

    anchors { top: true; left: true; right: true; bottom: true }
    color: "transparent"
    visible: false
    WlrLayershell.namespace: "toren:workspaces"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: switcher.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    property int selected: 0
    // [{ id, name, windows: [hyprctl client, oldest focus first], isNew }]
    property var spaces: []
    // the window being dragged: { win, from, w, h, grabX, grabY }, or null
    property var drag: null
    property real dragX: 0
    property real dragY: 0
    property bool superReleased: false
    // a dropped window is on its way: redraw when Hyprland lists it there
    property bool awaitingMove: false

    // ── the screen every tile is drawn as ───────────────────────────────
    readonly property var monitor: {
        const mons = HyprlandData.monitors;
        return mons.find(m => m.focused) ?? mons[0] ?? null;
    }
    // logical size: what window positions are measured in
    readonly property real screenW: {
        const m = switcher.monitor;
        if (!m) return 1920;
        return Math.max(1, ((m.transform % 2 === 1) ? m.height : m.width) / (m.scale || 1));
    }
    readonly property real screenH: {
        const m = switcher.monitor;
        if (!m) return 1080;
        return Math.max(1, ((m.transform % 2 === 1) ? m.width : m.height) / (m.scale || 1));
    }

    // keepId: stay on this workspace's tile (after a drop) instead of the next one
    function build(keepId = -1): void {
        const current = HyprlandData.activeWorkspace?.id ?? Hyprland.focusedMonitor?.activeWorkspace?.id ?? 1;
        const byId = {};
        for (const w of HyprlandData.windowList) {
            const id = w?.workspace?.id ?? 0;
            if (id <= 0 || id > 1000) continue;       // special and lock-screen workspaces
            if (!byId[id]) byId[id] = { id: id, name: w.workspace.name || String(id), windows: [], isNew: false };
            byId[id].windows.push(w);
        }
        if (!byId[current] && current > 0 && current <= 1000)
            byId[current] = { id: current, name: String(current), windows: [], isNew: false };
        const list = Object.values(byId).sort((a, b) => a.id - b.id);
        // older focus underneath, the last focused on top
        for (const s of list)
            s.windows.sort((a, b) => (b.focusHistoryID ?? 0) - (a.focusHistoryID ?? 0));
        const at = list.findIndex(s => s.id === current);
        const next = list.length > 1 ? (at + 1) % list.length : 0;
        let free = 1;
        while (byId[free]) free++;
        list.push({ id: free, name: String(free), windows: [], isNew: true });
        switcher.spaces = list;
        const kept = list.findIndex(s => s.id === keepId);
        switcher.selected = kept >= 0 ? kept : next;
    }

    function toplevelFor(address: string): var {
        const tops = ToplevelManager.toplevels.values;
        for (let i = 0; i < tops.length; i++)
            if (`0x${tops[i].HyprlandToplevel?.address}` === address)
                return tops[i];
        return null;
    }

    function iconFor(className: string): string {
        if (!className) return "";
        const icon = (className === "com.mitchellh.ghostty" || className === "ghostty")
            ? "com.mitchellh.ghostty"
            : AppSearch.guessIcon(className);
        const path = Quickshell.iconPath(icon);
        return path ? path : (Quickshell.iconPath("terminal") || "");
    }

    // A window's live picture. The compositor ends the stream when the window
    // changes size, which a drop makes it do, and all that shows of it is that
    // hasContent goes false: ask again until there is a picture.
    component LivePreview: ScreencopyView {
        id: preview
        property string address: ""
        property bool restarting: false
        readonly property bool wanted: switcher.visible && preview.address !== ""
        captureSource: preview.wanted && !preview.restarting ? switcher.toplevelFor(preview.address) : null
        live: true
        property Timer retry: Timer {
            interval: 150
            repeat: true
            running: preview.wanted && !preview.hasContent
            onTriggered: {
                preview.restarting = true;
                preview.restarting = false;
            }
        }
    }

    // ── open, move, go ──────────────────────────────────────────────────
    function toggle(): void {
        if (switcher.visible) {
            switcher.step(1);
            return;
        }
        HyprlandData.updateAll();
        switcher.build();
        switcher.superReleased = false;
        switcher.setWindowDragKey(false);
        switcher.visible = true;
        keys.forceActiveFocus();
    }
    // Super+Tab steps through the workspaces in use; the arrows reach the new one too
    function step(direction: int, withNew = false): void {
        const n = switcher.spaces.length - (withNew ? 0 : 1);
        if (n > 0)
            switcher.selected = (Math.min(switcher.selected, n - (direction > 0 ? 1 : 0)) + direction + n) % n;
    }
    // Super+drag is Hyprland's own "move the window", and Super is still held
    // here: while the switcher is up it has to let the drag through.
    function setWindowDragKey(on: bool): void {
        Quickshell.execDetached(["hyprctl", "eval", `if toren_window_drag then toren_window_drag:set_enabled(${on}) end`]);
    }
    Component.onCompleted: switcher.setWindowDragKey(true) // in case the shell went down while it was off

    // ── dragging a window to another workspace ──────────────────────────
    function tileAt(x: real, y: real): int {
        for (let i = 0; i < tiles.count; i++) {
            const t = tiles.itemAt(i);
            if (!t) continue;
            const p = t.mapFromItem(null, x, y);
            if (p.x >= 0 && p.y >= 0 && p.x < t.width && p.y < t.height) return i;
        }
        return -1;
    }
    function moveDrag(x: real, y: real): void {
        switcher.dragX = x;
        switcher.dragY = y;
        const i = switcher.tileAt(x, y);
        switcher.selected = i >= 0 ? i : switcher.spaces.findIndex(s => s.id === switcher.drag.from);
    }
    function drop(): void {
        const d = switcher.drag;
        const target = switcher.spaces[switcher.tileAt(switcher.dragX, switcher.dragY)];
        switcher.drag = null;
        if (d && target && target.id !== d.from) {
            switcher.awaitingMove = true;
            HyprDispatch.run(`movetoworkspacesilent ${target.id},address:${d.win.address}`);
        }
        if (switcher.superReleased)
            switcher.choose();
    }
    Connections {
        target: HyprlandData
        function onWindowListChanged() {
            if (!switcher.awaitingMove || !switcher.visible || switcher.drag) return;
            switcher.awaitingMove = false;
            switcher.build(switcher.spaces[switcher.selected]?.id ?? -1);
        }
    }

    function choose(): void {
        const s = switcher.spaces[switcher.selected];
        switcher.dismiss();
        if (s && s.id !== (HyprlandData.activeWorkspace?.id ?? -1))
            HyprDispatch.run(`workspace ${s.id}`);
    }
    function dismiss(): void {
        if (switcher.visible)
            switcher.setWindowDragKey(true);
        switcher.drag = null;
        switcher.awaitingMove = false;
        switcher.visible = false;
    }

    // ── layout: equal tiles in the screen's shape, as large as fit ──────
    readonly property real outerMargin: 64
    readonly property real gap: 24
    readonly property real titleSpace: 30
    readonly property real areaWidth: Math.max(100, switcher.width - outerMargin * 2)
    readonly property real areaHeight: Math.max(100, switcher.height - outerMargin * 2)
    readonly property var grid: {
        const n = switcher.spaces.length;
        const aspect = switcher.screenW / switcher.screenH;
        let best = { cols: 1, w: 0 };
        for (let c = 1; c <= Math.max(1, n); c++) {
            const rows = Math.ceil(Math.max(1, n) / c);
            const w = Math.min((areaWidth - gap * (c - 1)) / c,
                               ((areaHeight - gap * (rows - 1)) / rows - titleSpace) * aspect,
                               switcher.width * Config.options.overview.tileSize);
            // as large either way: side by side, not stacked
            if (w >= best.w) best = { cols: c, w: w };
        }
        return { cols: best.cols, w: best.w, h: best.w / aspect };
    }

    // Glass: Hyprland blurs what is behind (the toren:workspaces layer rule),
    // this tints it and lays a sheen from the top edge.
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.6)
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.16) }
            GradientStop { position: 0.35; color: Qt.rgba(1, 1, 1, 0.05) }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.02) }
        }
    }

    TapHandler {
        onTapped: switcher.dismiss()
    }

    Item {
        id: keys
        focus: true
        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Tab:
                switcher.step(1);
                break;
            case Qt.Key_Backtab:
                switcher.step(-1);
                break;
            case Qt.Key_Right:
                switcher.step(1, true);
                break;
            case Qt.Key_Left:
                switcher.step(-1, true);
                break;
            case Qt.Key_Down:
                switcher.step(switcher.grid.cols, true);
                break;
            case Qt.Key_Up:
                switcher.step(-switcher.grid.cols, true);
                break;
            case Qt.Key_N:
                switcher.selected = switcher.spaces.length - 1;
                switcher.choose();
                break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space:
                switcher.choose();
                break;
            case Qt.Key_Escape:
                switcher.dismiss();
                break;
            default:
                if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                    const i = switcher.spaces.findIndex(s => s.id === event.key - Qt.Key_0);
                    if (i >= 0) {
                        switcher.selected = i;
                        switcher.choose();
                    }
                    break;
                }
                return;
            }
            event.accepted = true;
        }
        // letting go of Super goes to the chosen workspace
        Keys.onReleased: event => {
            if (event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R || event.key === Qt.Key_Meta) {
                // mid-drag, the drop decides where to go
                if (switcher.drag) switcher.superReleased = true;
                else switcher.choose();
                event.accepted = true;
            }
        }
    }

    Grid {
        anchors.centerIn: parent
        columns: switcher.grid.cols
        columnSpacing: switcher.gap
        rowSpacing: switcher.gap

        Repeater {
            id: tiles
            model: switcher.spaces

            delegate: Item {
                id: tile
                required property var modelData
                required property int index
                readonly property bool picked: index === switcher.selected
                readonly property bool current: modelData.id === (HyprlandData.activeWorkspace?.id ?? -1)
                readonly property real sx: switcher.grid.w / switcher.screenW
                readonly property real sy: switcher.grid.h / switcher.screenH

                width: switcher.grid.w
                height: switcher.grid.h + switcher.titleSpace

                // the workspace as its screen: wallpaper, then its windows
                Rectangle {
                    id: frame
                    width: tile.width
                    height: switcher.grid.h
                    radius: 0
                    clip: true
                    color: tile.modelData.isNew ? Qt.rgba(1, 1, 1, tile.picked ? 0.14 : 0.07) : Appearance.colors.colLayer0

                    Image {
                        visible: !tile.modelData.isNew
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 640
                        source: {
                            const p = Config.options?.background?.wallpaperPath ?? "";
                            return (p === "" || /\.(mp4|webm|mkv|avi|mov)$/i.test(p))
                                ? (Config.options?.background?.thumbnailPath ?? "") : p;
                        }
                        opacity: 0.85
                    }

                    Repeater {
                        model: tile.modelData.windows

                        delegate: Rectangle {
                            id: win
                            required property var modelData
                            readonly property var mon: HyprlandData.monitors.find(m => m.id === win.modelData.monitor) ?? switcher.monitor
                            x: ((modelData.at?.[0] ?? 0) - (mon?.x ?? 0)) * tile.sx
                            y: ((modelData.at?.[1] ?? 0) - (mon?.y ?? 0)) * tile.sy
                            width: Math.max(8, (modelData.size?.[0] ?? 0) * tile.sx)
                            height: Math.max(8, (modelData.size?.[1] ?? 0) * tile.sy)
                            radius: 0
                            clip: true
                            color: Appearance.colors.colLayer1
                            opacity: switcher.drag?.win.address === win.modelData.address ? 0.25 : 1

                            IconImage {
                                anchors.centerIn: parent
                                implicitSize: Math.min(32, win.width / 3, win.height / 3)
                                source: switcher.iconFor(win.modelData["class"] || "")
                            }
                            LivePreview {
                                anchors.fill: parent
                                address: win.modelData.address
                            }
                        }
                    }

                    // nothing open here
                    Text {
                        visible: tile.modelData.windows.length === 0 && !tile.modelData.isNew
                        anchors.centerIn: parent
                        text: qsTr("Empty")
                        color: Appearance.colors.colSubtext
                        font.pixelSize: 13
                    }
                    Text {
                        visible: tile.modelData.isNew
                        anchors.centerIn: parent
                        text: "+"
                        color: Qt.rgba(1, 1, 1, tile.picked ? 1 : 0.75) // the glass is dark in every theme
                        font.pixelSize: 44
                        font.weight: Font.Light
                    }
                }

                // the chosen workspace: an ink ring, no colour
                Rectangle {
                    anchors.fill: frame
                    anchors.margins: -4
                    radius: 0
                    color: "transparent"
                    border.width: tile.picked ? 2 : 0
                    border.color: Appearance.colors.colOnLayer0
                }

                // its apps under it
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: switcher.grid.h + 9
                    spacing: 6
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: text !== ""
                        text: tile.modelData.isNew ? qsTr("New workspace") : tile.current ? qsTr("Here") : ""
                        color: Qt.rgba(1, 1, 1, tile.picked ? 1 : 0.75) // the glass is dark in every theme
                        font.pixelSize: 12
                        font.weight: tile.picked ? Font.DemiBold : Font.Normal
                    }
                    Repeater {
                        model: tile.modelData.windows.slice(0, 6)
                        delegate: IconImage {
                            required property var modelData
                            anchors.verticalCenter: parent?.verticalCenter
                            implicitSize: 16
                            source: switcher.iconFor(modelData["class"] || "")
                        }
                    }
                }

                MouseArea {
                    id: tileMouse
                    width: tile.width
                    height: switcher.grid.h
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: switcher.drag ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                    property point entered
                    property point pressedAt
                    property bool dragged: false

                    // the topmost window under a point of this tile
                    function windowAt(px: real, py: real): var {
                        for (let i = tile.modelData.windows.length - 1; i >= 0; i--) {
                            const w = tile.modelData.windows[i];
                            const mon = HyprlandData.monitors.find(m => m.id === w.monitor) ?? switcher.monitor;
                            const x = ((w.at?.[0] ?? 0) - (mon?.x ?? 0)) * tile.sx;
                            const y = ((w.at?.[1] ?? 0) - (mon?.y ?? 0)) * tile.sy;
                            const ww = (w.size?.[0] ?? 0) * tile.sx, wh = (w.size?.[1] ?? 0) * tile.sy;
                            if (px >= x && py >= y && px < x + ww && py < y + wh)
                                return { win: w, from: tile.modelData.id, w: ww, h: wh, grabX: px - x, grabY: py - y };
                        }
                        return null;
                    }

                    // The new tile waits for a real move: opening under a resting
                    // pointer must not send Super+Tab to an empty workspace.
                    onEntered: {
                        entered = Qt.point(mouseX, mouseY);
                        if (!tile.modelData.isNew) switcher.selected = tile.index;
                    }
                    onPressed: mouse => {
                        dragged = false;
                        pressedAt = Qt.point(mouse.x, mouse.y);
                    }
                    onPositionChanged: mouse => {
                        if (!pressed) {
                            if (Math.abs(mouse.x - entered.x) + Math.abs(mouse.y - entered.y) > 6)
                                switcher.selected = tile.index;
                            return;
                        }
                        if (!dragged && Math.abs(mouse.x - pressedAt.x) + Math.abs(mouse.y - pressedAt.y) > 10) {
                            dragged = true;
                            switcher.drag = windowAt(pressedAt.x, pressedAt.y);
                        }
                        if (switcher.drag) {
                            const p = mapToItem(null, mouse.x, mouse.y);
                            switcher.moveDrag(p.x, p.y);
                        }
                    }
                    onReleased: if (switcher.drag) switcher.drop()
                    onCanceled: switcher.drag = null
                    onClicked: {
                        if (dragged) return;
                        switcher.selected = tile.index;
                        switcher.choose();
                    }
                }
            }
        }
    }

    // the dragged window, following the pointer
    Rectangle {
        visible: switcher.drag !== null
        x: switcher.dragX - (switcher.drag?.grabX ?? 0)
        y: switcher.dragY - (switcher.drag?.grabY ?? 0)
        width: switcher.drag?.w ?? 0
        height: switcher.drag?.h ?? 0
        radius: 0
        clip: true
        opacity: 0.9
        color: Appearance.colors.colLayer1
        border.width: 1
        border.color: Appearance.colors.colOnLayer0
        IconImage {
            anchors.centerIn: parent
            implicitSize: 32
            source: switcher.iconFor(switcher.drag?.win["class"] ?? "")
        }
        LivePreview {
            anchors.fill: parent
            anchors.margins: 1
            address: switcher.drag?.win.address ?? ""
        }
    }
}
