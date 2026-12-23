import QtQuick
import Quickshell.Io
import Quickshell.Widgets
import qs.Ui.Singletons

// What this store is: its version, where its software comes from, and the
// people who made it.
Flickable {
    id: about

    property string version: ""
    property int itemCount: 0

    // The people with commits in the store, in the order of how many. Their
    // pictures come from GitHub; a letter stands in until one arrives.
    readonly property var contributors: [
        { login: "mohitjoer", id: 105838181 },
        { login: "contibuter001", id: 236892440 }
    ]
    readonly property string source: "https://github.com/Toren-Linux/Toren-store"
    readonly property string issues: "https://github.com/mohitjoer/Toren-Linux/issues"

    property string system: ""

    contentHeight: page.height + Tokens.s5 * 2
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    FileView {
        path: "/etc/os-release"
        printErrors: false
        onLoaded: about.system = (/^PRETTY_NAME="?([^"\n]*)/m.exec(text()) || ["", ""])[1]
    }

    component Heading: Text {
        color: Tokens.ink
        font.family: Tokens.display
        font.pixelSize: 19
        font.weight: Font.DemiBold
        Accessible.role: Accessible.Heading
        Accessible.name: text
    }

    // A plate that opens a page in the browser.
    component Link: Rectangle {
        id: link
        property string url: ""
        property string label: ""
        activeFocusOnTab: true
        radius: Tokens.radiusCard
        color: linkHover.hovered ? Tokens.tint16 : Tokens.tint5
        border.width: Tokens.border
        border.color: link.activeFocus ? Tokens.bone : Tokens.lineSoft
        Behavior on color { ColorAnimation { duration: Tokens.snap } }
        function follow() { Qt.openUrlExternally(link.url); }
        Accessible.role: Accessible.Link
        Accessible.name: link.label
        Accessible.onPressAction: link.follow()
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                link.follow();
                event.accepted = true;
            }
        }
        HoverHandler { id: linkHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: link.follow() }
    }

    Column {
        id: page
        x: Tokens.s5
        y: Tokens.s5
        width: Math.min(about.width - Tokens.s5 * 2, 760)
        spacing: Tokens.s6

        Row {
            spacing: Tokens.s4
            Image {
                source: Qt.resolvedUrl("assets/logo-mark.png")
                sourceSize: Qt.size(144, 144)
                width: 72
                height: 72
                fillMode: Image.PreserveAspectFit
                mipmap: true
                Accessible.ignored: true
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.s1
                Text {
                    text: I18n.tr("Toren Store")
                    color: Tokens.ink
                    font.family: Tokens.display
                    font.pixelSize: Tokens.fValue
                    font.weight: Font.DemiBold
                }
                Text {
                    width: page.width - 72 - Tokens.s4
                    text: I18n.tr("Apps, plugins and looks for Toren Linux, in one place.")
                    color: Tokens.inkDim
                    font.family: Tokens.ui
                    font.pixelSize: Tokens.fBody
                    wrapMode: Text.Wrap
                }
            }
        }

        Rectangle {
            width: parent.width
            height: facts.height + Tokens.s2 * 2
            radius: Tokens.radiusCard
            color: Tokens.tint5
            border.width: Tokens.border
            border.color: Tokens.lineSoft

            Column {
                id: facts
                x: Tokens.s4
                y: Tokens.s2
                width: parent.width - Tokens.s4 * 2
                Repeater {
                    model: [
                        { label: I18n.tr("Version"), value: about.version },
                        { label: I18n.tr("System"), value: about.system },
                        { label: I18n.tr("In the store"), value: about.itemCount > 0 ? I18n.tr("%1 items").arg(about.itemCount) : "" },
                        { label: I18n.tr("Apps come from"), value: I18n.tr("Void Linux packages and Flathub") },
                        { label: I18n.tr("Licence"), value: "GPL-3.0" }
                    ].filter(fact => fact.value !== "")
                    delegate: Item {
                        id: fact
                        required property var modelData
                        required property int index
                        width: facts.width
                        height: 40
                        Rectangle {
                            visible: fact.index > 0
                            width: parent.width
                            height: 1
                            color: Tokens.lineSoft
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: fact.modelData.label
                            color: Tokens.inkDim
                            font.family: Tokens.ui
                            font.pixelSize: Tokens.fBody
                        }
                        Text {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: fact.modelData.value
                            color: Tokens.ink
                            font.family: Tokens.ui
                            font.pixelSize: Tokens.fBody
                            font.weight: Font.Medium
                        }
                    }
                }
            }
        }

        Column {
            width: parent.width
            spacing: Tokens.s3
            Heading { text: I18n.tr("Contributors") }
            Flow {
                width: parent.width
                spacing: Tokens.s2
                Repeater {
                    model: about.contributors
                    // The picture alone; the name is there for screen readers.
                    delegate: Link {
                        id: person
                        required property var modelData
                        objectName: "toren-store-contributor-" + modelData.login
                        url: "https://github.com/" + modelData.login
                        label: modelData.login
                        width: 40
                        height: 40
                        radius: 20
                        ClippingRectangle {
                            anchors { fill: parent; margins: 2 }
                            radius: width / 2
                            color: Tokens.tint16
                            Text {
                                anchors.centerIn: parent
                                visible: picture.status !== Image.Ready
                                text: person.modelData.login.charAt(0).toUpperCase()
                                color: Tokens.ink
                                font.family: Tokens.display
                                font.pixelSize: 16
                            }
                            Image {
                                id: picture
                                anchors.fill: parent
                                source: "https://avatars.githubusercontent.com/u/" + person.modelData.id + "?v=4&s=96"
                                asynchronous: true
                                mipmap: true
                                fillMode: Image.PreserveAspectCrop
                            }
                        }
                    }
                }
            }
        }

        Row {
            spacing: Tokens.s3
            Repeater {
                model: [
                    { label: I18n.tr("Source code"), icon: "code", url: about.source },
                    { label: I18n.tr("Report a problem"), icon: "bug_report", url: about.issues }
                ]
                delegate: Link {
                    id: plate
                    required property var modelData
                    url: modelData.url
                    label: modelData.label
                    width: plateRow.width + Tokens.s4 * 2
                    height: 36
                    Row {
                        id: plateRow
                        anchors.centerIn: parent
                        spacing: Tokens.s2
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: plate.modelData.icon
                            color: Tokens.inkDim
                            font.family: "Material Symbols Rounded"
                            font.pixelSize: 18
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: plate.modelData.label
                            color: Tokens.ink
                            font.family: Tokens.ui
                            font.pixelSize: Tokens.fSmall
                            font.weight: Font.Medium
                        }
                    }
                }
            }
        }
    }
}
