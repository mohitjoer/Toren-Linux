import QtQuick
import Quickshell.Io
import qs.Ui.Singletons

// Pick a still picture: Toren's wallpapers and ~/Pictures/Wallpapers as
// thumbnails, and a last tile that browses for any other file.
Item {
    id: pick

    property string current: ""
    signal chose(string path)
    signal browse()

    property var found: []
    // The same picture is often in both folders; show it once. A chosen file
    // from anywhere else leads the list, so the choice is always visible.
    readonly property var paths: {
        var names = {}, out = [];
        for (var i = 0; i < found.length; i++) {
            var name = found[i].split("/").pop();
            if (names[name] !== undefined) {
                if (found[i] === current) out[names[name]] = current;
                continue;
            }
            names[name] = out.length;
            out.push(found[i]);
        }
        if (current !== "" && out.indexOf(current) < 0) out.unshift(current);
        return out;
    }
    function url(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/"); }

    implicitHeight: grid.implicitHeight

    Process {
        running: true
        command: ["toren-hubd", "look", "wallpapers"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { pick.found = JSON.parse(this.text) || []; } catch (e) { pick.found = []; }
            }
        }
    }

    Grid {
        id: grid
        width: parent.width
        columns: Math.max(2, Math.floor((width + spacing) / (Tokens.px(150) + spacing)))
        spacing: Tokens.s2
        readonly property real cellW: Math.floor((width - (columns - 1) * spacing) / columns)

        Repeater {
            model: pick.paths.concat([""])

            Rectangle {
                id: tile
                required property string modelData
                readonly property bool browser: modelData === ""
                readonly property bool on: !browser && modelData === pick.current

                function activate() { if (browser) pick.browse(); else pick.chose(modelData) }

                width: grid.cellW
                height: Math.round(width * 9 / 16)
                color: hover.hovered ? Tokens.tint16 : Tokens.tint10
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: browser ? I18n.tr("Choose a picture…") : modelData.split("/").pop()
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                        activate();
                        event.accepted = true;
                    }
                }

                Image {
                    anchors.fill: parent
                    source: tile.browser || !pick.visible ? "" : pick.url(tile.modelData)
                    sourceSize.width: 320
                    asynchronous: true
                    fillMode: Image.PreserveAspectCrop
                    clip: true
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Tokens.swap } }
                }

                Text {
                    visible: tile.browser
                    anchors.centerIn: parent
                    width: parent.width - Tokens.s3
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: I18n.tr("Choose a picture…")
                    color: Tokens.ink
                    font.family: Tokens.ui
                    font.pixelSize: Tokens.fMicro
                }

                Rectangle { // tick on the one in use
                    visible: tile.on
                    anchors { right: parent.right; top: parent.top; margins: Tokens.s1 }
                    width: Tokens.px(20); height: width
                    radius: Tokens.radius
                    color: Tokens.sun
                    Text {
                        anchors.centerIn: parent
                        text: "✓"
                        color: Tokens.inkOnSun
                        font.family: Tokens.ui
                        font.pixelSize: Tokens.fMicro
                        font.weight: Font.Bold
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    border.width: tile.on || tile.activeFocus ? 2 : 1
                    border.color: tile.on || tile.activeFocus ? Tokens.sun : (hover.hovered ? Tokens.lineStrong : Tokens.lineSoft)
                }

                HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: tile.activate() }
            }
        }
    }
}
