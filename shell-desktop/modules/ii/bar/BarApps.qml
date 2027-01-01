pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

// The pinned and running apps as small icons in the bar: the dock's list
// (TaskbarApps), for a desktop without a dock. Click focuses the app, going
// through its windows, or starts it; the middle button opens another window and
// the right one pins it.
GridLayout {
    id: root
    property bool vertical: false
    flow: vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
    rowSpacing: 2
    columnSpacing: 2

    Repeater {
        model: ScriptModel {
            objectProp: "appId"
            values: TaskbarApps.apps
        }
        delegate: MouseArea {
            id: app
            required property var modelData
            readonly property bool separator: modelData.appId === "SEPARATOR"
            readonly property var windows: modelData.toplevels ?? []
            readonly property bool focusedApp: windows.some(w => w.activated)
            property var entry: TaskbarApps.entryFor(modelData.appId)
            property int last: -1

            Connections {
                target: DesktopEntries
                function onApplicationsChanged() { app.entry = TaskbarApps.entryFor(app.modelData.appId); }
            }

            visible: !separator
            implicitWidth: 28
            implicitHeight: 28
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            onClicked: event => {
                if (event.button === Qt.RightButton)
                    TaskbarApps.togglePin(modelData.appId);
                else if (event.button === Qt.MiddleButton || windows.length === 0)
                    TaskbarApps.launch(modelData.appId, entry);
                else {
                    last = (last + 1) % windows.length;
                    windows[last].activate();
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: Appearance.corner(4)
                color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, app.containsMouse ? 0.88 : app.focusedApp ? 0.92 : 1)
            }
            IconImage {
                anchors.centerIn: parent
                implicitSize: 18
                source: Quickshell.iconPath(app.entry?.icon || AppSearch.guessIcon(app.modelData.appId), "image-missing")
            }
            Rectangle { // open: a short mark on the bar's outer side
                visible: app.windows.length > 0
                width: root.vertical ? 2 : (app.focusedApp ? 12 : 4)
                height: root.vertical ? (app.focusedApp ? 12 : 4) : 2
                color: app.focusedApp ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                x: root.vertical ? (Config.options.bar.bottom ? parent.width : -2) : (parent.width - width) / 2
                y: root.vertical ? (parent.height - height) / 2 : parent.height - 1
            }
            StyledToolTip {
                extraVisibleCondition: app.containsMouse
                text: app.entry?.name || app.modelData.appId
            }
        }
    }
}
