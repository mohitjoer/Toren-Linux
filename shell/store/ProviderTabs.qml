import QtQuick
import qs.Ui
import qs.Ui.Singletons

// A strip of filters under the page title. Themes uses it to browse colour schemes per
// provider; the Decor tab uses it to switch between its picture catalogues.
// Entries are plain names, or {key, label} pairs when the label and the value
// differ. The leading All plate and the trailing plate are optional, so a strip
// can be just its entries.
Item {
    id: tabs

    property var providers: []        // names, or {key, label} objects
    property string active: ""        // the picked key
    property string allLabel: I18n.tr("ALL")   // "" hides the leading plate
    property string trailingLabel: "" // "" hides the trailing plate
    property string trailingKey: ""
    property int installableCount: 0  // uninstalled items in the focused entry
    property bool busy: false

    signal picked(string filter)
    signal installAll()
    implicitHeight: 44

    component Plate: Rectangle {
        id: plate
        property string label: ""
        property bool on: false
        signal chose()
        width: plateText.implicitWidth + Tokens.s5
        height: 28
        radius: Tokens.radiusCard
        color: plate.on ? Tokens.tint16 : (ph.hovered ? Tokens.tint10 : "transparent")
        border.width: Tokens.border
        border.color: plate.activeFocus ? Tokens.bone : (plate.on ? "transparent" : Tokens.lineSoft)
        activeFocusOnTab: true
        Behavior on color { ColorAnimation { duration: Tokens.snap } }
        Accessible.role: Accessible.Button
        Accessible.name: plate.label
        Accessible.onPressAction: plate.chose()
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                plate.chose();
                event.accepted = true;
            }
        }
        Text {
            id: plateText
            anchors.centerIn: parent
            text: Tokens.sentence(I18n.tr(plate.label))
            color: plate.on ? Tokens.ink : (plate.activeFocus ? Tokens.ink : Tokens.inkDim)
            font.family: Tokens.ui
            font.pixelSize: 12
            font.weight: Font.Medium
            Behavior on color { ColorAnimation { duration: Tokens.snap } }
        }
        HoverHandler { id: ph; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: plate.chose() }
    }

    Flickable {
        id: strip
        anchors {
            left: parent.left; leftMargin: Tokens.s5
            right: installAllBtn.left; rightMargin: Tokens.s4
            verticalCenter: parent.verticalCenter
        }
        height: 30
        contentWidth: plateRow.width
        contentHeight: height
        clip: true
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds

        Row {
            id: plateRow
            height: parent.height
            spacing: Tokens.s2

            Plate {
                objectName: "toren-store-provider-all"
                visible: tabs.allLabel !== ""
                label: tabs.allLabel
                on: tabs.active === ""
                onChose: tabs.picked("")
            }
            Repeater {
                model: tabs.providers
                delegate: Plate {
                    required property var modelData
                    readonly property string entryKey: (modelData && modelData.key !== undefined)
                            ? String(modelData.key) : String(modelData)
                    readonly property string entryLabel: (modelData && modelData.label !== undefined)
                            ? String(modelData.label) : String(modelData)
                    objectName: "toren-store-provider-" + entryKey
                    label: entryLabel
                    on: tabs.active === entryKey
                    onChose: tabs.picked(entryKey)
                }
            }
            Plate {
                objectName: "toren-store-provider-mine"
                visible: tabs.trailingLabel !== ""
                label: tabs.trailingLabel
                on: tabs.active === tabs.trailingKey && tabs.trailingKey !== ""
                onChose: tabs.picked(tabs.trailingKey)
            }
        }
    }

    Btn {
        id: installAllBtn
        objectName: "toren-store-provider-install-all"
        anchors { right: parent.right; rightMargin: Tokens.s5; verticalCenter: parent.verticalCenter }
        visible: tabs.active !== "" && tabs.active !== "__mine__" && tabs.installableCount > 0
        text: tabs.busy ? I18n.tr("INSTALLING") : (I18n.tr("INSTALL ALL / ") + tabs.installableCount)
        armed: !tabs.busy
        onAct: tabs.installAll()
        Accessible.role: Accessible.Button
        Accessible.name: installAllBtn.text
        Accessible.onPressAction: tabs.installAll()
    }
}
