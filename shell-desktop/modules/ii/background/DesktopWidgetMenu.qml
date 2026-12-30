pragma ComponentBehavior: Bound
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick

/**
 * What every widget on the wallpaper can do: its size, a lock, and hiding it.
 * A button in the top right corner shows it while the pointer is on the widget;
 * a right click opens it too. `rows` come first: { icon, label, picked() }.
 */
Item {
    id: root

    required property Item target
    required property var screen
    required property bool locked
    required property real current
    property real low: 0.5
    property real high: 2.5
    property bool shown: false
    property var rows: []
    property bool overPanel: false
    readonly property bool hinted: over.hovered || shown

    signal scaled(real value)
    signal lockToggled
    signal hidden

    anchors.fill: parent

    function step(by) {
        scaled(Math.max(low, Math.min(Math.round((current + by) * 10) / 10, high)));
    }

    HoverHandler {
        id: over
    }
    // The panel can reach past the widget, so crossing over to it takes a moment.
    Timer {
        interval: 500
        running: root.shown && !over.hovered && !root.overPanel
        onTriggered: root.shown = false
    }

    component Glyph: RippleButton {
        id: glyph
        property string symbol
        implicitWidth: 28
        implicitHeight: 28
        buttonRadius: Appearance.rounding.full
        contentItem: MaterialSymbol {
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            iconSize: 18
            color: Appearance.colors.colOnLayer2
            text: glyph.symbol
        }
    }

    Rectangle {
        anchors {
            right: parent.right
            top: parent.top
            margins: 3
        }
        width: 28
        height: 28
        radius: 14
        visible: over.hovered && !root.shown
        color: Appearance.m3colors.m3surfaceContainerHigh
        Glyph {
            anchors.fill: parent
            symbol: "more_vert"
            onClicked: root.shown = true
        }
    }

    // Built when it is opened: it is closed nearly always.
    Loader {
        active: root.shown
        sourceComponent: Rectangle {
            id: panel
            // Placed once, on the screen: the size buttons stay under the pointer
            // while the widget grows.
            Component.onCompleted: {
                x = Math.max(-root.target.x, Math.min(root.width - width - 8, root.screen.width - root.target.x - width));
                const top = Config.options.bar.vertical || Config.options.bar.bottom ? 0 : Appearance.sizes.barHeight;
                y = Math.max(top - root.target.y, Math.min(8, root.screen.height - root.target.y - height));
            }
            width: column.width + 8
            height: column.height + 8
            radius: Appearance.rounding.small
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: 1
            border.color: Appearance.colors.colLayer0Border

            HoverHandler {
                onHoveredChanged: root.overPanel = hovered
            }
            Component.onDestruction: root.overPanel = false
            // A press between the rows is not a drag of the widget.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }

            Column {
                id: column
                x: 4
                y: 4

                Item {
                    visible: !root.locked
                    width: 230
                    height: 34
                    MaterialSymbol {
                        x: 16
                        anchors.verticalCenter: parent.verticalCenter
                        iconSize: 18
                        color: Appearance.colors.colOnLayer2
                        text: "open_in_full"
                    }
                    StyledText {
                        x: 42
                        anchors.verticalCenter: parent.verticalCenter
                        color: Appearance.colors.colOnLayer2
                        text: Translation.tr("Size")
                    }
                    Row {
                        anchors {
                            right: parent.right
                            rightMargin: 4
                            verticalCenter: parent.verticalCenter
                        }
                        Glyph {
                            symbol: "remove"
                            onClicked: root.step(-0.1)
                        }
                        StyledText {
                            width: 46
                            anchors.verticalCenter: parent.verticalCenter
                            horizontalAlignment: Text.AlignHCenter
                            color: Appearance.colors.colOnLayer2
                            text: Math.round(root.current * 100) + "%"
                        }
                        Glyph {
                            symbol: "add"
                            onClicked: root.step(0.1)
                        }
                    }
                }

                Repeater {
                    model: root.rows.concat([
                        { icon: root.locked ? "lock_open" : "lock", label: root.locked ? Translation.tr("Unlock") : Translation.tr("Lock in place"), picked: () => {
                            root.shown = false; // the rows move: Hide would be under the pointer
                            root.lockToggled();
                        } },
                        { icon: "visibility_off", label: Translation.tr("Hide"), picked: () => root.hidden() }
                    ])
                    delegate: RippleButton {
                        id: row
                        required property var modelData
                        width: 230
                        implicitHeight: 34
                        buttonRadius: Appearance.rounding.verysmall
                        onClicked: modelData.picked()
                        contentItem: Row {
                            leftPadding: 8
                            spacing: 8
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                iconSize: 18
                                color: Appearance.colors.colOnLayer2
                                text: row.modelData.icon
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                color: Appearance.colors.colOnLayer2
                                text: row.modelData.label
                            }
                        }
                    }
                }
            }
        }
    }
}
