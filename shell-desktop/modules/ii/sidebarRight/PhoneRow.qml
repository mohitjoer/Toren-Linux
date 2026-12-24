pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell

// The connected phone on one slim line: its name and battery, Ring to find
// it, and its page in Settings. Not shown without a phone.
Rectangle {
    id: root

    readonly property var battery: Phone.phone?.battery ?? null

    visible: Phone.here
    radius: Appearance.corner(2)
    color: "transparent"
    border.width: 1
    border.color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.84)
    implicitHeight: 38

    component Act: Rectangle {
        id: act
        property string icon
        property string label
        signal clicked()

        implicitWidth: 38
        implicitHeight: 28
        radius: Appearance.corner(2)
        color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, mouse.containsMouse ? 0.92 : 1)

        MaterialSymbol {
            anchors.centerIn: parent
            text: act.icon
            iconSize: 18
            color: Appearance.colors.colOnLayer1
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: act.clicked()
        }
        StyledToolTip {
            extraVisibleCondition: mouse.containsMouse
            text: act.label
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 5
        spacing: 4

        MaterialSymbol {
            text: "smartphone"
            iconSize: 18
            color: Appearance.colors.colPrimary
        }
        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            text: Phone.phone?.name ?? ""
            font.pixelSize: Appearance.font.pixelSize.smallie
            font.weight: Font.Medium
            color: Appearance.colors.colOnLayer1
            elide: Text.ElideRight
        }
        MaterialSymbol {
            visible: root.battery?.charging ?? false
            text: "bolt"
            iconSize: 14
            fill: 1
            color: Appearance.colors.colPrimary
        }
        StyledText {
            visible: root.battery !== null
            Layout.rightMargin: 4
            text: `${root.battery?.charge ?? 0}%`
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: (root.battery?.charge ?? 100) <= 15 && !(root.battery?.charging ?? false) ? Appearance.colors.colError : Appearance.colors.colOnLayer1
        }
        Act {
            icon: "notifications_active"
            label: Translation.tr("Make it ring")
            onClicked: Phone.ring()
        }
        Act {
            icon: "upload_file"
            label: Translation.tr("Send a file")
            onClicked: {
                GlobalStates.sidebarRightOpen = false;
                Quickshell.execDetached(["toren-shell", "hub", "open", "phone"]);
            }
        }
    }
}
