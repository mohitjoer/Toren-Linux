pragma ComponentBehavior: Bound
import QtQuick
import qs.Ui.Singletons

// Choosing by picture: a small screen for each place the bar can stand, or for
// each of its designs, drawn at the place it stands now.
Row {
    id: root
    property var options: []
    property string current: ""
    property string position: "Top"
    property bool designs: false
    signal chose(string key)

    spacing: Tokens.px(10)
    activeFocusOnTab: true
    Keys.onPressed: event => {
        var step = event.key === Qt.Key_Right ? 1 : event.key === Qt.Key_Left ? -1 : 0;
        var next = root.options.indexOf(root.current) + step;
        if (step === 0 || next < 0 || next >= root.options.length) return;
        root.chose(root.options[next]);
        event.accepted = true;
    }

    Repeater {
        model: root.options
        Column {
            id: choice
            required property string modelData
            readonly property bool on: root.current === modelData
            width: (root.width - (root.options.length - 1) * root.spacing) / root.options.length
            spacing: Tokens.px(6)
            Accessible.role: Accessible.RadioButton
            Accessible.name: I18n.tr(modelData)
            Accessible.checked: on

            Rectangle {
                id: screen
                width: parent.width
                height: Math.round(width * (root.designs ? 0.6 : 0.46))
                radius: Tokens.radius
                color: hover.hovered && !choice.on ? Tokens.tint10 : Tokens.tint5
                border.width: choice.on ? 2 : 1
                border.color: choice.on ? Tokens.sun : (root.activeFocus ? Tokens.lineStrong : Tokens.tint5)

                readonly property string side: root.designs ? root.position : choice.modelData
                readonly property bool upright: side === "Left" || side === "Right"
                readonly property int thick: root.designs ? Tokens.px(14) : Tokens.px(7)
                readonly property int pad: Tokens.px(7)

                Rectangle { // the bar
                    id: strip
                    width: screen.upright ? screen.thick : parent.width - 2 * screen.pad
                    height: screen.upright ? parent.height - 2 * screen.pad : screen.thick
                    x: screen.side === "Right" ? parent.width - width - screen.pad : screen.pad
                    y: screen.side === "Bottom" ? parent.height - height - screen.pad : screen.pad
                    color: root.designs ? Tokens.tint10 : (choice.on ? Tokens.sun : Tokens.inkFaint)

                    // what stands on it, in this design: the launcher, three
                    // workspaces with the second one active, then some icons
                    Repeater {
                        model: root.designs ? 7 : 0
                        Item {
                            id: mark
                            required property int index
                            readonly property string design: choice.modelData
                            readonly property bool workspace: index >= 1 && index <= 3
                            readonly property bool active: index === 2
                            readonly property real along: index < 4 ? Tokens.px(5) + index * Tokens.px(8)
                                : (screen.upright ? strip.height : strip.width) - Tokens.px(5) - (7 - index) * Tokens.px(7)
                            x: screen.upright ? 0 : along
                            y: screen.upright ? along : 0
                            width: screen.upright ? strip.width : Tokens.px(8)
                            height: screen.upright ? Tokens.px(8) : strip.height

                            Rectangle { // pills: a box behind each group
                                visible: mark.design === "Pills"
                                anchors.fill: parent
                                anchors.leftMargin: screen.upright ? 2 : 0; anchors.rightMargin: anchors.leftMargin
                                anchors.topMargin: screen.upright ? 0 : 2; anchors.bottomMargin: anchors.topMargin
                                color: Tokens.tint16
                            }
                            Rectangle { // blocks: the active number filled
                                visible: mark.design === "Blocks" && mark.active
                                anchors.centerIn: parent
                                width: Tokens.px(9); height: width
                                color: Tokens.sun
                            }
                            Rectangle { // line: a mark at the edge
                                visible: mark.design === "Line" && mark.active
                                width: screen.upright ? 2 : parent.width
                                height: screen.upright ? parent.height : 2
                                color: Tokens.sun
                            }
                            Text {
                                visible: mark.workspace && (mark.design === "Line" || mark.design === "Blocks")
                                anchors.centerIn: parent
                                text: mark.index
                                color: !mark.active ? Tokens.inkDim : mark.design === "Blocks" ? Tokens.inkOnSun : Tokens.sun
                                font.family: Tokens.ui; font.pixelSize: Tokens.px(7); font.weight: Font.Bold
                            }
                            Rectangle {
                                visible: !(mark.workspace && (mark.design === "Line" || mark.design === "Blocks"))
                                anchors.centerIn: parent
                                readonly property int dot: Tokens.px(3)
                                width: mark.active && !screen.upright ? Tokens.px(7) : dot
                                height: mark.active && screen.upright ? Tokens.px(7) : dot
                                radius: dot / 2
                                color: mark.index === 0 || mark.active ? Tokens.sun : Tokens.inkDim
                            }
                        }
                    }
                }
                Rectangle { // a window in the room that is left
                    readonly property int gap: Tokens.px(6)
                    x: screen.pad + (screen.side === "Left" ? strip.width + gap : 0)
                    y: screen.pad + (screen.side === "Top" ? strip.height + gap : 0)
                    width: parent.width - 2 * screen.pad - (screen.upright ? strip.width + gap : 0)
                    height: parent.height - 2 * screen.pad - (screen.upright ? 0 : strip.height + gap)
                    color: "transparent"
                    border.width: 1
                    border.color: Tokens.lineSoft
                }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: I18n.tr(choice.modelData)
                color: choice.on ? Tokens.ink : Tokens.inkMuted
                font.family: Tokens.ui; font.pixelSize: Tokens.px(11)
                font.weight: choice.on ? Font.DemiBold : Font.Medium
            }
            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: root.chose(choice.modelData) }
        }
    }
}
