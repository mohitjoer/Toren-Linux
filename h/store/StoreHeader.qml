import QtQuick
import qs.Ui.Singletons

// The top bar: who we are, one search field in the middle for the whole store,
// and the "i" that opens the About page. The sections live in StoreRail.
Item {
    id: header

    property string query: ""
    property bool offline: false
    property bool searchActive: false
    property int resultCount: 0
    property bool aboutOpen: false

    signal aboutRequested()
    signal queryEdited(string value)
    signal searchActivated()
    signal searchEscaped()

    implicitHeight: 60

    function focusSearch() { searchField.forceActiveFocus(); }

    Item {
        id: tier1
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: parent.height

        Row {
            anchors { left: parent.left; leftMargin: Tokens.s5; verticalCenter: parent.verticalCenter }
            spacing: Tokens.s3
            Image {
                source: Qt.resolvedUrl("assets/logo-mark.png")
                sourceSize.width: 48
                sourceSize.height: 48
                fillMode: Image.PreserveAspectFit
                width: 24; height: 24
                mipmap: true
                anchors.verticalCenter: parent.verticalCenter
                // The mark is decorative; the wordmark carries the name.
                Accessible.ignored: true
            }
            Text {
                text: I18n.tr("Toren Store")
                color: Tokens.ink
                font.family: Tokens.display
                font.pixelSize: 17
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Rectangle {
            id: searchBox
            objectName: "toren-store-header-search"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(520, header.width * 0.44)
            height: 36
            radius: Tokens.radiusCard
            color: searchField.activeFocus ? Tokens.tint10 : Tokens.tint5
            border.width: Tokens.border
            border.color: searchField.activeFocus ? Tokens.lineStrong : Tokens.lineSoft
            Behavior on border.color { ColorAnimation { duration: Tokens.snap } }

            Item {
                id: mag
                width: 15; height: 15
                anchors { left: parent.left; leftMargin: Tokens.s3; verticalCenter: parent.verticalCenter }
                readonly property color glyph: searchField.activeFocus ? Tokens.ink : Tokens.inkDim
                Rectangle {
                    x: 0; y: 0; width: 10; height: 10; radius: 5
                    color: "transparent"; border.width: 1.5; border.color: mag.glyph
                }
                Rectangle {
                    x: 9; y: 10; width: 6; height: 1.5; radius: 1
                    color: mag.glyph; rotation: 45; transformOrigin: Item.TopLeft
                }
            }

            TextInput {
                id: searchField
                objectName: "toren-store-header-search-field"
                anchors {
                    left: mag.right; leftMargin: Tokens.s2
                    right: countLabel.left; rightMargin: Tokens.s2
                    verticalCenter: parent.verticalCenter
                }
                Component.onCompleted: text = header.query
                color: Tokens.ink
                selectionColor: Tokens.tint16
                selectedTextColor: Tokens.ink
                font.family: Tokens.ui
                font.pixelSize: Tokens.fBody
                clip: true
                activeFocusOnTab: true
                Accessible.role: Accessible.EditableText
                Accessible.name: header.offline ? I18n.tr("Search Toren Store (offline)") : I18n.tr("Search Toren Store")
                Accessible.description: I18n.tr("Type to filter the store")
                onTextEdited: header.queryEdited(text)
                onActiveFocusChanged: if (activeFocus) header.searchActivated()
                Keys.onEscapePressed: event => {
                    header.searchEscaped();
                    event.accepted = true;
                }
                Connections {
                    target: header
                    function onQueryChanged() {
                        if (searchField.text !== header.query)
                            searchField.text = header.query;
                    }
                }

                Text {
                    anchors.fill: parent
                    visible: searchField.text === ""
                    text: header.offline ? I18n.tr("Search the store (offline)") : I18n.tr("Search the store")
                    color: Tokens.inkMuted
                    font: searchField.font
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
            }

            Text {
                id: countLabel
                anchors { right: parent.right; rightMargin: Tokens.s3; verticalCenter: parent.verticalCenter }
                visible: header.searchActive && header.query !== ""
                text: header.resultCount === 1
                        ? I18n.tr("%1 result").arg(header.resultCount)
                        : I18n.tr("%1 results").arg(header.resultCount)
                color: Tokens.inkFaint
                font.family: Tokens.ui
                font.pixelSize: Tokens.fMicro
            }

            HoverHandler { cursorShape: Qt.IBeamCursor }
            TapHandler { onTapped: searchField.forceActiveFocus() }
        }

        Rectangle {
            id: info
            objectName: "toren-store-header-about"
            anchors { right: parent.right; rightMargin: Tokens.s5; verticalCenter: parent.verticalCenter }
            width: 36
            height: 36
            radius: Tokens.radiusCard
            color: header.aboutOpen ? Tokens.tint10 : (infoHover.hovered ? Tokens.tint5 : "transparent")
            border.width: info.activeFocus ? Tokens.border : 0
            border.color: Tokens.bone
            activeFocusOnTab: true
            Behavior on color { ColorAnimation { duration: Tokens.snap } }
            Accessible.role: Accessible.Button
            Accessible.name: I18n.tr("About")
            Accessible.onPressAction: header.aboutRequested()
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    header.aboutRequested();
                    event.accepted = true;
                }
            }
            Text {
                anchors.centerIn: parent
                text: "info"
                color: header.aboutOpen ? Tokens.sun : (infoHover.hovered ? Tokens.ink : Tokens.inkDim)
                font.family: "Material Symbols Rounded"
                font.pixelSize: 22
            }
            HoverHandler { id: infoHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: header.aboutRequested() }
        }
    }
}
