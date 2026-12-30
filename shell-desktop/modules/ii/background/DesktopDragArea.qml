import qs.modules.common
import QtQuick

/**
 * Drags `target` over the wallpaper. It stays under the pointer: MouseArea's own
 * drag drops the first movements, so a quick one is lost whole.
 */
MouseArea {
    id: area

    required property Item target
    required property var screen
    property bool movable: true
    // Not under the bar.
    readonly property real ceiling: Config.options.bar.vertical || Config.options.bar.bottom ? 0 : Appearance.sizes.barHeight
    readonly property bool moving: _moving
    property bool _moving: false
    property point _grip
    signal dropped

    cursorShape: !movable ? Qt.ArrowCursor : pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

    function follow(mouse) {
        if (!movable || !(_moving || Math.abs(mouse.x - _grip.x) > 3 || Math.abs(mouse.y - _grip.y) > 3))
            return;
        _moving = true;
        const at = mapToItem(target.parent, mouse.x, mouse.y);
        target.x = Math.max(0, Math.min(at.x - _grip.x, screen.width - target.width));
        target.y = Math.max(ceiling, Math.min(at.y - _grip.y, screen.height - target.height));
    }

    onPressed: mouse => _grip = Qt.point(mouse.x, mouse.y)
    onPositionChanged: mouse => {
        if (pressedButtons & Qt.LeftButton)
            follow(mouse);
    }
    onReleased: mouse => {
        if (mouse.button === Qt.LeftButton)
            follow(mouse);
        if (!_moving)
            return;
        target.x = Math.round(target.x / 8) * 8;
        target.y = Math.max(ceiling, Math.round(target.y / 8) * 8);
        _moving = false;
        dropped();
    }
    onCanceled: _moving = false
}
