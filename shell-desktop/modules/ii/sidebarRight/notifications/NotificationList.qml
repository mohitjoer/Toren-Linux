import qs.modules.common
import qs.modules.common.widgets
import qs.services
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    NotificationListView { // Scrollable window
        id: listview
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.topMargin: 8
        anchors.bottom: parent.bottom

        clip: true
        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: listview.width
                height: listview.height
                radius: Appearance.corner(10)
            }
        }

        popup: false
    }

    // Placeholder when list is empty
    Item {
        anchors.fill: parent
        anchors.topMargin: header.height
        visible: Notifications.list.length === 0
        opacity: visible ? 1 : 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
        }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 6

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                iconSize: 32
                color: Appearance.m3colors.m3outline
                text: "notifications_none"
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.m3colors.m3outline
                text: Translation.tr("No notifications")
            }
        }
    }

    RowLayout { // Title and count, then the list's two actions
        id: header
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            leftMargin: 2
        }
        height: 32
        spacing: 8

        StyledText {
            font.weight: Font.DemiBold
            text: Translation.tr("Notifications")
        }
        StyledText {
            Layout.fillWidth: true
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smallie
            text: Notifications.list.length > 0 ? Notifications.list.length : ""
        }
        NotificationStatusButton {
            Layout.fillWidth: false
            buttonIcon: "notifications_paused"
            toggled: Notifications.silent
            onClicked: () => {
                Notifications.silent = !Notifications.silent;
            }
            StyledToolTip {
                text: Translation.tr("Silent")
            }
        }
        NotificationStatusButton {
            Layout.fillWidth: false
            visible: Notifications.list.length > 0
            buttonText: Translation.tr("Clear all")
            onClicked: () => {
                Notifications.discardAllNotifications()
            }
        }
    }
}
