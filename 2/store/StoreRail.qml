import QtQuick
import qs.Ui.Singletons

// The sections of the store down the left edge, an icon over its name. What the
// reader already has sits apart at the bottom, with a count when updates wait.
FocusScope {
    id: rail

    property string view: "discover"
    property string categoryID: ""
    property var categories: []
    property int updateCount: 0
    property bool searchActive: false

    signal routeRequested(string view, string categoryID)

    readonly property var icons: ({
        apps: "apps", barstyles: "toolbar", plugins: "extension", themes: "palette",
        colorschemes: "palette", rices: "palette", bundles: "package_2", decors: "wallpaper"
    })

    implicitWidth: 84

    component RailButton: Item {
        id: button
        property string icon: ""
        property string label: ""
        property bool active: false
        property int badge: 0
        signal chose()
        width: rail.width
        height: 62
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: button.label
        Accessible.description: button.badge > 0 ? I18n.tr("%1 updates").arg(button.badge) : ""
        Accessible.onPressAction: button.chose()
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                button.chose();
                event.accepted = true;
            }
        }

        Rectangle {
            anchors { fill: parent; leftMargin: 6; rightMargin: 6; topMargin: 2; bottomMargin: 2 }
            radius: Tokens.radius
            color: button.active ? Tokens.tint10 : (hover.hovered ? Tokens.tint5 : "transparent")
            border.width: button.activeFocus ? Tokens.border : 0
            border.color: Tokens.bone
            Behavior on color { ColorAnimation { duration: Tokens.snap } }

            Rectangle {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: 3
                height: button.active ? 22 : 0
                radius: 1.5
                color: Tokens.sun
                Behavior on height { NumberAnimation { duration: Tokens.move; easing.type: Tokens.ease } }
            }
        }
        Column {
            anchors.centerIn: parent
            spacing: 3
            Text {
                id: glyph
                anchors.horizontalCenter: parent.horizontalCenter
                text: button.icon
                color: button.active ? Tokens.sun : Tokens.inkDim
                font.family: "Material Symbols Rounded"
                font.pixelSize: 23
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, button.width - 16)
                text: button.label
                color: button.active || hover.hovered ? Tokens.ink : Tokens.inkDim
                font.family: Tokens.ui
                font.pixelSize: Tokens.fMicro
                font.weight: button.active ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight
            }
        }
        Rectangle {
            visible: button.badge > 0
            x: button.width / 2 + 7
            y: 6
            width: Math.max(16, badgeText.implicitWidth + 8)
            height: 16
            radius: 8
            color: Tokens.sun
            Text {
                id: badgeText
                anchors.centerIn: parent
                text: button.badge
                color: Tokens.inkOnSun
                font.family: Tokens.ui
                font.pixelSize: 10
                font.weight: Font.DemiBold
            }
        }
        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: button.chose() }
    }

    Flickable {
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: library.top }
        contentHeight: sections.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: sections
            RailButton {
                objectName: "toren-store-header-discover"
                icon: "home"
                label: I18n.tr("Home")
                active: rail.view === "discover" && rail.categoryID === "" && !rail.searchActive
                onChose: rail.routeRequested("discover", "")
            }
            Repeater {
                model: rail.categories
                delegate: RailButton {
                    required property var modelData
                    readonly property string key: String(modelData.id || "")
                    objectName: "toren-store-header-category-" + key
                    icon: rail.icons[key] || "category"
                    // "Themes & Rices" has no room here; the page carries the full name.
                    label: I18n.tr(String(modelData.name || key)).split(" & ")[0]
                    active: rail.view === "discover" && rail.categoryID === key && !rail.searchActive
                    onChose: rail.routeRequested("discover", key)
                }
            }
        }
    }
    RailButton {
        id: library
        objectName: "toren-store-header-library"
        anchors { bottom: parent.bottom; bottomMargin: Tokens.s2 }
        icon: "inventory_2"
        label: I18n.tr("Library")
        badge: rail.updateCount
        active: rail.view === "library" && !rail.searchActive
        onChose: rail.routeRequested("library", "")
    }
}
