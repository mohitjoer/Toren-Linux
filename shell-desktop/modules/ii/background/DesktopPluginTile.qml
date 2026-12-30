pragma ComponentBehavior: Bound
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions as CF
import qs.PluginKit
import QtQuick

/**
 * One plugin on the wallpaper: a card to drag, to resize from its corner, and to
 * right-click. The plugin draws only what is on the card.
 */
Item {
    id: tile

    required property string pluginId
    required property var screen

    readonly property var entry: DesktopPlugins.entries[pluginId]
    readonly property var placement: entry?.placement?.desktopWidget ?? ({})
    readonly property var settings: entry?.manifest?.metadata?.settings ?? []
    readonly property bool locked: placement.locked === true
    readonly property real padding: 16
    property real s: 1

    function limit(value, low, high) {
        return Math.max(low, Math.min(value, Math.max(low, high)));
    }
    readonly property bool held: mover.pressed || corner.pressed
    // Saving takes a moment. Until the file says what was just done here, what
    // it says is older than what is on the screen.
    property string saved: ""
    function position() {
        if (held || saving.running)
            return;
        tile.x = limit(placement.x ?? 72, 0, screen.width - width);
        tile.y = limit(placement.y ?? screen.height - height - 120, 0, screen.height - height);
    }
    function restore() {
        if (!entry || held)
            return;
        if (saving.running && JSON.stringify([placement.x, placement.y, placement.scale ?? 1]) !== saved)
            return;
        saving.stop();
        tile.s = limit(placement.scale ?? 1, 0.5, 2.5);
        position();
    }
    function save(extra) {
        saved = JSON.stringify([Math.round(x), Math.round(y), Number(extra?.[0] ?? placement.scale ?? 1)]);
        saving.restart();
        DesktopPlugins.place(pluginId, ["desktopWidget", Math.round(x), Math.round(y)].concat(extra ?? []));
    }
    Timer {
        id: saving
        interval: 3000
        onTriggered: tile.restore()
    }

    width: (content.item?.implicitWidth ?? 0) + 2 * padding * s
    height: (content.item?.implicitHeight ?? 0) + 2 * padding * s
    visible: content.item !== null
    z: menu.shown ? 1 : 0

    onPlacementChanged: restore()
    onWidthChanged: position()
    onHeightChanged: position()

    DesktopDragArea {
        id: mover
        anchors.fill: parent
        target: tile
        screen: tile.screen
        movable: !tile.locked
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: mouse => menu.shown = mouse.button === Qt.RightButton && !menu.shown
        onDropped: tile.save()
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

    DesktopResizeCorner {
        id: corner
        visible: !tile.locked
        target: tile
        current: tile.s
        hinted: menu.hinted
        onScaled: value => tile.s = value
        onDone: tile.save([tile.s.toFixed(2)])
    }

    DesktopWidgetMenu {
        id: menu
        target: tile
        screen: tile.screen
        locked: tile.locked
        current: tile.s
        onScaled: value => {
            tile.s = value;
            tile.save([value.toFixed(2)]);
        }
        onLockToggled: tile.save([tile.s.toFixed(2), !tile.locked])
        onHidden: DesktopPlugins.place(tile.pluginId, ["enabled", "false"])
        // The plugin's `toggle` and `choice` settings.
        rows: tile.settings.filter(setting => setting.type === "toggle" || setting.type === "choice").map(setting => {
            const api = DesktopPlugins.apis[tile.pluginId];
            const now = api?.pluginSettings[setting.key];
            if (setting.type === "toggle")
                return { icon: now ? "check_box" : "check_box_outline_blank", label: setting.label, picked: () => api.saveSetting(setting.key, !now) };
            const at = setting.options.findIndex(option => option.value === now);
            return {
                icon: "tune",
                label: setting.label + ": " + (setting.options[at]?.label ?? ""),
                picked: () => api.saveSetting(setting.key, setting.options[(at + 1) % setting.options.length].value)
            };
        })
    }
}
