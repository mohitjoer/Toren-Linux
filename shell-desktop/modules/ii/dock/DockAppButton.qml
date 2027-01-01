// Toren: The desktop's dock button
// without the window-count marks under a running app's icon.
import qs.services
import qs.modules.common
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets

DockButton {
    id: root
    property var appToplevel
    property var appListRoot
    property int lastFocused: -1
    // A lower dock has smaller icons.
    property real iconSize: Math.round((bubble ? 29 : 35) * Math.min(1, Config.options.dock.height / 60))
    readonly property bool bubble: Config.options.dock.style === "bubbles" && !isSeparator
    buttonRadius: bubble ? Appearance.rounding.full : Appearance.rounding.normal
    colBackground: bubble ? Appearance.colors.colPrimaryContainer : ColorUtils.transparentize(Appearance.colors.colLayer1Hover, 1)
    colBackgroundHover: bubble ? Appearance.colors.colPrimaryContainerHover : Appearance.colors.colLayer1Hover
    property real countDotWidth: 10
    property real countDotHeight: 4
    property bool appIsActive: appToplevel?.toplevels ? (appToplevel.toplevels.find(t => (t.activated == true)) !== undefined) : false

    readonly property bool isSeparator: appToplevel?.appId === "SEPARATOR"
    property var desktopEntry: resolveDesktopEntry()

    function resolveDesktopEntry() {
        return root.isSeparator ? null : TaskbarApps.entryFor(appToplevel?.appId);
    }
    function launchApp() {
        TaskbarApps.launch(appToplevel?.appId, root.desktopEntry);
    }

    enabled: !isSeparator
    implicitWidth: isSeparator ? 1 : implicitHeight - topInset - bottomInset

    Connections {
        target: DesktopEntries

        function onApplicationsChanged() {
            root.desktopEntry = root.resolveDesktopEntry();
        }
    }

    Loader {
        active: isSeparator
        anchors {
            fill: parent
            topMargin: dockVisualBackground.margin + dockRow.padding + Appearance.insets.normal
            bottomMargin: dockVisualBackground.margin + dockRow.padding + Appearance.insets.normal
        }
        sourceComponent: DockSeparator {}
    }

    Loader {
        anchors.fill: parent
        active: appToplevel?.toplevels ? appToplevel.toplevels.length > 0 : false
        sourceComponent: MouseArea {
            id: mouseArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            onEntered: {
                appListRoot.lastHoveredButton = root
                appListRoot.buttonHovered = true
                lastFocused = appToplevel.toplevels.length - 1
            }
            onExited: {
                if (appListRoot.lastHoveredButton === root) {
                    appListRoot.buttonHovered = false
                }
            }
        }
    }

    onClicked: {
        if (!appToplevel?.toplevels || appToplevel.toplevels.length === 0) {
            root.launchApp();
            return;
        }
        lastFocused = (lastFocused + 1) % appToplevel.toplevels.length
        appToplevel.toplevels[lastFocused].activate()
    }

    middleClickAction: () => {
        root.launchApp();
    }

    altAction: () => {
        if (appToplevel?.appId) {
            TaskbarApps.togglePin(appToplevel.appId);
        }
    }

    contentItem: Loader {
        active: !isSeparator
        sourceComponent: Item {
            anchors.centerIn: parent

            Loader {
                id: iconImageLoader
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                }
                active: !root.isSeparator
                sourceComponent: IconImage {
                    source: {
                        if (root.desktopEntry && root.desktopEntry.icon) {
                            return Quickshell.iconPath(root.desktopEntry.icon, "image-missing");
                        }
                        return Quickshell.iconPath(AppSearch.guessIcon(appToplevel?.appId ?? ""), "image-missing");
                    }
                    implicitSize: root.iconSize
                }
            }

            Rectangle {
                visible: (appToplevel?.toplevels?.length ?? 0) > 0
                anchors.top: iconImageLoader.bottom
                anchors.topMargin: 2
                anchors.horizontalCenter: iconImageLoader.horizontalCenter
                width: root.appIsActive ? root.countDotWidth : root.countDotHeight
                height: root.countDotHeight
                radius: height / 2
                color: root.appIsActive
                    ? Appearance.colors.colPrimary
                    : ColorUtils.transparentize(Appearance.colors.colOnLayer1, 0.35)
                Behavior on width {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }

            Loader {
                active: Config.options.dock.monochromeIcons
                anchors.fill: iconImageLoader
                sourceComponent: Item {
                    Desaturate {
                        id: desaturatedIcon
                        visible: false // There's already color overlay
                        anchors.fill: parent
                        source: iconImageLoader
                        desaturation: 0.8
                    }
                    ColorOverlay {
                        anchors.fill: desaturatedIcon
                        source: desaturatedIcon
                        color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.9)
                    }
                }
            }
        }
    }
}
