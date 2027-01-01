import QtQuick
import "Singletons"

// The tab bar, once. Selection is typography, not a coloured bar: the active
// plate inverts to bone and its label takes the sheet's // lead, the reference
// poster's `001 // ABOUT` register. One fixed layout on every page: the lead is
// a slot reserved on EVERY plate and only inked when active, so selecting a tab
// never widens it or shoves the tabs beside it sideways.
Row {
    id: tabs

    property var options: []        // list of labels
    property string current: ""
    signal chose(string label)

    spacing: Tokens.cards ? 0 : Tokens.s2
    // The band shares out a width, so it needs one: across its parent, with the
    // same margin at both ends, unless the page says otherwise.
    width: Tokens.cards && parent ? parent.width - 2 * x : implicitWidth

    // the card look: one band across the page, shared out evenly; the chosen
    // part is filled with the accent
    Repeater {
        model: tabs.options
        Rectangle {
            id: plate
            required property string modelData
            required property int index
            readonly property bool on: tabs.current === modelData

            // the lead slot is in the row on every plate, so the width is the
            // same whether the plate is inked or not
            width: Tokens.cards ? tabs.width / tabs.options.length : lab.implicitWidth + Tokens.s3 * 2
            height: 34
            radius: Tokens.radius
            // the card look: one band, curved only at its ends
            readonly property int startR: Tokens.cards && index > 0 ? 0 : Tokens.radius
            readonly property int endR: Tokens.cards && index < tabs.options.length - 1 ? 0 : Tokens.radius
            topLeftRadius: startR; bottomLeftRadius: startR
            topRightRadius: endR; bottomRightRadius: endR
            color: Tokens.cards
                ? (on ? Qt.rgba(Tokens.sun.r, Tokens.sun.g, Tokens.sun.b, 0.2) : (tap.pressed ? Tokens.tint16 : (th.hovered ? Tokens.tint10 : Tokens.tint5)))
                : (on ? Tokens.bone : (tap.pressed ? Tokens.tint16 : (th.hovered ? Tokens.tint5 : "transparent")))
            border.width: Tokens.cards ? 0 : Tokens.border
            border.color: on ? Tokens.bone : Tokens.line
            Behavior on color { ColorAnimation { duration: Tokens.snap } }

            Row {
                id: lab
                anchors.centerIn: parent
                spacing: Tokens.s2
                Text {
                    id: lead
                    visible: !Tokens.cards
                    text: "//"
                    opacity: plate.on ? 1 : 0
                    color: Tokens.inkOnBoneDim
                    font.family: Tokens.mono
                    font.pixelSize: 10
                    anchors.verticalCenter: parent.verticalCenter
                    Behavior on opacity { NumberAnimation { duration: Tokens.snap } }
                }
                Text {
                    width: Tokens.cards ? Math.min(implicitWidth, plate.width - 8) : implicitWidth
                    elide: Text.ElideRight
                    // translate the display, emit the original value on tap so the
                    // tab key still matches for filtering/selection.
                    text: Tokens.cards ? I18n.tr(plate.modelData) : I18n.tr(plate.modelData).toUpperCase()
                    color: Tokens.cards ? (plate.on ? Tokens.ink : Tokens.inkDim) : (plate.on ? Tokens.inkOnBone : Tokens.inkDim)
                    font.family: Tokens.ui
                    font.pixelSize: Tokens.cards ? 12 : 11
                    font.weight: Font.Medium
                    font.letterSpacing: Tokens.cards ? 0 : Tokens.trackLabel
                    anchors.verticalCenter: parent.verticalCenter
                    Behavior on color { ColorAnimation { duration: Tokens.snap } }
                }
            }
            HoverHandler { id: th; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: tap; onTapped: tabs.chose(plate.modelData) }
        }
    }
}
