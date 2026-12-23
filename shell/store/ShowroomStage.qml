import QtQuick
import qs.Ui.Singletons
import "lib/store.js" as StoreLogic

// The top of the home page: a large panel that turns through a few picks, and
// two more beside it. It waits while the pointer is on it or something installs,
// so a button never changes product under the reader's hand.
Item {
    id: stage

    property var slides: []
    property var tiles: []
    property string busyKey: ""
    property string installStage: ""
    property bool reducedMotion: false
    property int index: 0

    signal installRequested(var item)
    signal detailsRequested(var item)

    implicitHeight: 296
    onSlidesChanged: if (index >= slides.length) index = 0

    function step(delta) {
        if (slides.length > 0)
            index = (index + delta + slides.length) % slides.length;
    }

    Timer {
        interval: 8000
        repeat: true
        running: stage.visible && stage.enabled && stage.slides.length > 1 && !stage.reducedMotion
                && stage.busyKey === "" && !hover.hovered && !main.activeFocus
        onTriggered: stage.step(1)
    }

    FocusScope {
        id: main
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: stage.tiles.length > 0 ? Math.round((parent.width - Tokens.s3) * 0.68) : parent.width
        HoverHandler { id: hover }

        Repeater {
            // By position, so a catalogue refresh updates the panels in place.
            model: stage.slides.length
            delegate: HeroPanel {
                required property int index
                readonly property bool current: index === stage.index
                anchors.fill: parent
                item: stage.slides[index] || null
                opacity: current ? 1 : 0
                visible: opacity > 0
                enabled: current
                z: current ? 1 : 0
                busyKey: stage.busyKey
                installStage: stage.installStage
                reducedMotion: stage.reducedMotion
                Behavior on opacity {
                    enabled: !stage.reducedMotion
                    NumberAnimation { duration: Tokens.durNormal; easing.type: Tokens.ease }
                }
                onOpened: stage.detailsRequested(item)
                onInstallRequested: stage.installRequested(item)
            }
        }

        Row {
            anchors { bottom: parent.bottom; bottomMargin: Tokens.s2; horizontalCenter: parent.horizontalCenter }
            visible: stage.slides.length > 1
            z: 3
            Repeater {
                model: stage.slides.length
                delegate: Item {
                    id: dot
                    required property int index
                    width: 18
                    height: 18
                    Accessible.role: Accessible.Button
                    Accessible.name: I18n.tr("Show pick %1 of %2").arg(index + 1).arg(stage.slides.length)
                    Accessible.onPressAction: stage.index = index
                    Rectangle {
                        anchors.centerIn: parent
                        width: dot.index === stage.index ? 14 : 6
                        height: 6
                        radius: 3
                        color: dot.index === stage.index ? Tokens.ink : Tokens.inkFaint
                        Behavior on width { NumberAnimation { duration: Tokens.move } }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: stage.index = dot.index
                    }
                }
            }
        }
    }

    Column {
        anchors { left: main.right; leftMargin: Tokens.s3; right: parent.right; top: parent.top; bottom: parent.bottom }
        spacing: Tokens.s3
        Repeater {
            model: stage.tiles.length
            delegate: HeroPanel {
                required property int index
                width: parent.width
                height: (stage.height - Tokens.s3 * (stage.tiles.length - 1)) / stage.tiles.length
                compact: true
                item: stage.tiles[index] || null
                busyKey: stage.busyKey
                installStage: stage.installStage
                reducedMotion: stage.reducedMotion
                onOpened: stage.detailsRequested(item)
            }
        }
    }
}
