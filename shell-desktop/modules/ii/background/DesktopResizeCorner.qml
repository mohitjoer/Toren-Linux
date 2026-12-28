import qs.modules.common
import qs.modules.common.widgets
import QtQuick

/** The bottom right corner of a desktop widget: pull it to scale the widget. */
MouseArea {
    id: corner

    required property Item target
    required property real current
    property real low: 0.5
    property real high: 2.5
    property bool hinted: false
    property real _scale: 1
    property real _width: 1
    property real _x: 0
    signal scaled(real value)
    signal done

    anchors {
        right: parent.right
        bottom: parent.bottom
    }
    width: 26
    height: 26
    preventStealing: true
    cursorShape: Qt.SizeFDiagCursor

    onPressed: mouse => {
        _scale = current;
        _width = target.width;
        _x = mapToItem(target.parent, mouse.x, 0).x;
    }
    onPositionChanged: mouse => {
        const grown = _width + mapToItem(target.parent, mouse.x, 0).x - _x;
        scaled(Math.max(low, Math.min(_scale * grown / _width, high)));
    }
    onReleased: done()

    MaterialSymbol {
        anchors {
            right: parent.right
            bottom: parent.bottom
            margins: 2
        }
        rotation: 45
        text: "chevron_right"
        iconSize: 18
        color: Appearance.colors.colOnLayer0
        opacity: corner.hinted || corner.pressed ? 1 : 0
    }
}
