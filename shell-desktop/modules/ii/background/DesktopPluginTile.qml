pragma ComponentBehavior: Bound
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.common.functions as CF
import qs.PluginKit
import QtQuick

/**
 * One plugin on the wallpaper: a card to drag, to resize from its corner, and to
 * right-click. The plugin draws only what is on the card.
 */
AbstractWidget {
    id: tile

    required property string pluginId
    required property var screen

    readonly property var entry: DesktopPlugins.entries[pluginId]
    readonly property var placement: entry?.placement?.desktopWidget ?? ({})
    readonly property var settings: entry?.manifest?.metadata?.settings ?? []
    readonly property bool locked: placement.locked === true
    readonly property real padding: 16
    readonly property real savedScale: placement.scale ?? 1
    property real s: 1

    function limit(value, low, high) {
        return Math.max(low, Math.min(value, Math.max(low, high)));
    }
    function restore() {
        if (!entry || pressed || corner.pressed)
            return;
        tile.s = limit(savedScale, 0.5, 2.5);
        tile.x = limit(placement.x ?? 72, 0, screen.width - width);
        tile.y = limit(placement.y ?? screen.height - height - 120, 0, screen.height - height);
    }
    function save(extra) {
        DesktopPlugins.place(pluginId, ["desktopWidget", Math.round(x), Math.round(y)].concat(extra ?? []));
    }

    width: (content.item?.implicitWidth ?? 0) + 2 * padding * s
    height: (content.item?.implicitHeight ?? 0) + 2 * padding * s
    visible: content.item !== null
    draggable: !locked
    drag.minimumX: 0
    drag.minimumY: 0
    drag.maximumX: Math.max(0, screen.width - width)
    drag.maximumY: Math.max(0, screen.height - height)
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    animateXPos: false
    animateYPos: false

    onPlacementChanged: restore()
    onWidthChanged: restore()
    onHeightChanged: restore()

    HoverHandler {
        onHoveredChanged: {
            if (!hovered)
                menu.shown = false;
        }
    }

    property point pressedAt
    onPressed: mouse => {
        pressedAt = Qt.point(x, y);
        if (mouse.button === Qt.RightButton)
            menu.shown = !menu.shown;
        else
            menu.shown = false;
    }
    onReleased: {
        if (x !== pressedAt.x || y !== pressedAt.y) {
            x = Math.round(x / 8) * 8;
            y = Math.round(y / 8) * 8;
            save();
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Appearance.rounding.normal
        color: CF.ColorUtils.transparentize(Appearance.colors.colLayer0, 0.12)
        border.width: 1
        border.color: Appearance.colors.colLayer0Border
    }

    PluginObjectSlot {
        id: content
        x: tile.padding * tile.s
        y: tile.padding * tile.s
        source: {
            const view = tile.entry?.manifest.entryPoints?.content;
            return view ? "file://" + tile.entry.dir + "/" + view : "";
        }
        configure: item => {
            // A plugin declares only what it reads.
            const give = (name, value) => {
                if (name in item)
                    item[name] = value;
            };
            give("pluginApi", Qt.binding(() => DesktopPlugins.apis[tile.pluginId] ?? null));
            give("s", Qt.binding(() => tile.s));
            give("screen", tile.screen);
            give("density", "full");
            give("active", Qt.binding(() => tile.visible));
        }
    }

    MouseArea {
        id: corner
        visible: !tile.locked
        anchors {
            right: parent.right
            bottom: parent.bottom
        }
        width: 18
        height: 18
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.SizeFDiagCursor
        property real startScale: 1
        property real startWidth: 1
        property real startX: 0
        onPressed: mouse => {
            startScale = tile.s;
            startWidth = tile.width;
            startX = mapToItem(tile.parent, mouse.x, 0).x;
        }
        onPositionChanged: mouse => {
            if (!pressed)
                return;
            const grown = startWidth + mapToItem(tile.parent, mouse.x, 0).x - startX;
            tile.s = tile.limit(startScale * grown / startWidth, 0.5, 2.5);
        }
        onReleased: tile.save([tile.s.toFixed(2)])

        MaterialSymbol {
            anchors.centerIn: parent
            rotation: 45
            text: "chevron_right"
            iconSize: 14
            color: Appearance.colors.colSubtext
            opacity: tile.containsMouse || corner.containsMouse || corner.pressed ? 1 : 0
        }
    }

    Rectangle {
        id: menu
        property bool shown: false
        // `toggle` and `choice` settings, then what every tile has.
        readonly property var rows: tile.settings.filter(setting => setting.type === "toggle" || setting.type === "choice").concat([
            { action: "lock", icon: tile.locked ? "lock_open" : "lock", label: tile.locked ? Translation.tr("Unlock") : Translation.tr("Lock in place") },
            { action: "hide", icon: "visibility_off", label: Translation.tr("Hide") }
        ])
        visible: shown
        anchors {
            right: parent.right
            top: parent.top
            margins: 8
        }
        z: 1
        width: menuRows.width + 8
        height: menuRows.height + 8
        radius: Appearance.rounding.small
        color: Appearance.m3colors.m3surfaceContainerHigh
        border.width: 1
        border.color: Appearance.colors.colLayer0Border

        function pick(row) {
            const now = DesktopPlugins.apis[tile.pluginId]?.pluginSettings[row.key];
            if (row.action === "hide") {
                DesktopPlugins.place(tile.pluginId, ["enabled", "false"]);
            } else if (row.action === "lock") {
                tile.save([tile.s.toFixed(2), !tile.locked]);
                menu.shown = false;
            } else if (row.type === "toggle") {
                DesktopPlugins.apis[tile.pluginId].saveSetting(row.key, !now);
            } else {
                const at = row.options.findIndex(option => option.value === now);
                DesktopPlugins.apis[tile.pluginId].saveSetting(row.key, row.options[(at + 1) % row.options.length].value);
            }
        }
        function describe(row) {
            const now = DesktopPlugins.apis[tile.pluginId]?.pluginSettings[row.key];
            if (row.type === "choice")
                return row.label + ": " + (row.options.find(option => option.value === now)?.label ?? "");
            return row.label;
        }

        Column {
            id: menuRows
            x: 4
            y: 4
            Repeater {
                id: menuRepeater
                model: menu.rows
                delegate: RippleButton {
                    id: menuRow
                    required property var modelData
                    width: 230
                    implicitHeight: 34
                    buttonRadius: Appearance.rounding.verysmall
                    onClicked: menu.pick(modelData)
                    contentItem: Row {
                        leftPadding: 8
                        spacing: 8
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            iconSize: 18
                            color: Appearance.colors.colOnLayer2
                            text: menuRow.modelData.icon ?? (menuRow.modelData.type === "choice" ? "tune" : DesktopPlugins.apis[tile.pluginId]?.pluginSettings[menuRow.modelData.key] ? "check_box" : "check_box_outline_blank")
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            color: Appearance.colors.colOnLayer2
                            text: menu.describe(menuRow.modelData)
                        }
                    }
                }
            }
        }
    }
}
