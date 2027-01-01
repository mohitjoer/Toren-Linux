import QtQuick
import "Singletons"

// ratio. for quantities where the felt effect outranks the number. the track
// is 42% of the cell; the cell's numeral is the readout, so this stays mute.
Item {
    id: slid
    property real value: 0
    property real from: 0
    property real to: 100
    property real step: 0.01
    signal modified(real v)

    readonly property real frac: to > from ? (value - from) / (to - from) : 0
    implicitHeight: 24

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: 4
        color: Tokens.cards ? Tokens.tint16 : "transparent"
        border.width: Tokens.cards ? 0 : Tokens.border
        border.color: hh.hovered ? Tokens.lineStrong : Tokens.line
        antialiasing: false
    }
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width * slid.frac
        height: 4
        color: Tokens.cards ? Tokens.sun : Tokens.ink
        antialiasing: false
    }
    Rectangle {
        x: Math.min(parent.width - width, Math.max(0, parent.width * slid.frac - width / 2))
        anchors.verticalCenter: parent.verticalCenter
        width: Tokens.cards ? 12 : 6
        height: Tokens.cards ? 12 : 17
        radius: Tokens.cards ? 6 : 0
        color: Tokens.cards ? Tokens.sun : Tokens.ink
        antialiasing: Tokens.cards
    }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: (p) => slid.seat(p.position.x) }
    DragHandler {
        target: null
        onCentroidChanged: if (active) slid.seat(centroid.position.x)
    }
    function seat(x) {
        var f = Math.max(0, Math.min(1, x / width));
        modified(Math.round(Math.round((from + f * (to - from)) / step) * step * 100) / 100);
    }
}
