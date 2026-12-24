import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io

import qs.modules.ii.sidebarRight.quickToggles
import qs.modules.ii.sidebarRight.quickToggles.classicStyle

import qs.modules.ii.sidebarRight.bluetoothDevices
import qs.modules.ii.sidebarRight.dns
import qs.modules.ii.sidebarRight.nightLight
import qs.modules.ii.sidebarRight.volumeMixer
import qs.modules.ii.sidebarRight.wifiNetworks

Item {
    id: root
    property int sidebarWidth: Appearance.sizes.sidebarWidth
    property int sidebarPadding: 14
    property bool showAudioOutputDialog: false
    property bool showAudioInputDialog: false
    property bool showBluetoothDialog: false
    property bool showNightLightDialog: false
    property bool showWifiDialog: false
    property bool showDnsDialog: false
    property bool editMode: false

    Connections {
        target: GlobalStates
        function onSidebarRightOpenChanged() {
            if (!GlobalStates.sidebarRightOpen) {
                root.showWifiDialog = false;
                root.showDnsDialog = false;
                root.showBluetoothDialog = false;
                root.showNightLightDialog = false;
                root.showAudioOutputDialog = false;
                root.showAudioInputDialog = false;
            }
        }
    }

    implicitHeight: sidebarRightBackground.implicitHeight
    implicitWidth: sidebarRightBackground.implicitWidth

    StyledRectangularShadow {
        target: sidebarRightBackground
    }
    Rectangle {
        id: sidebarRightBackground

        anchors.fill: parent
        implicitHeight: parent.height - Appearance.sizes.hyprlandGapsOut * 2
        implicitWidth: sidebarWidth - Appearance.sizes.hyprlandGapsOut * 2
        // Solid: the window behind must not show through the controls.
        color: Appearance.colors.colLayer0Base
        border.width: 1
        border.color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.84)
        radius: Appearance.corner(2)

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: sidebarPadding
            spacing: 10

            SystemButtonRow {
                Layout.fillHeight: false
                Layout.fillWidth: true
            }

            Loader {
                id: slidersLoader
                Layout.fillWidth: true
                visible: active
                active: {
                    const configQuickSliders = Config.options.sidebar.quickSliders
                    if (!configQuickSliders.enable) return false
                    if (!configQuickSliders.showMic && !configQuickSliders.showVolume && !configQuickSliders.showBrightness) return false;
                    return true;
                }
                sourceComponent: QuickSliders {}
            }

            LoaderedQuickPanelImplementation {
                styleName: "classic"
                sourceComponent: ClassicQuickPanel {}
            }

            LoaderedQuickPanelImplementation {
                styleName: "android"
                sourceComponent: AndroidQuickPanel {
                    editMode: root.editMode
                }
            }

            Rectangle {
                id: layoutCard
                Layout.fillWidth: true
                radius: Appearance.corner(2)
                color: "transparent"
                border.width: 1
                border.color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.84)
                implicitHeight: 38

                readonly property int workspaceId: Hyprland.focusedMonitor?.activeWorkspace?.id ?? 0
                property var layouts: ({})
                readonly property string current: layoutCard.layouts[String(layoutCard.workspaceId)] ?? "default"

                FileView {
                    path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/toren/layouts.json"
                    watchChanges: true
                    printErrors: false
                    onFileChanged: reload()
                    onLoaded: {
                        try {
                            layoutCard.layouts = JSON.parse(text()).workspaces ?? {};
                        } catch (e) {
                            layoutCard.layouts = {};
                        }
                    }
                    onLoadFailed: layoutCard.layouts = {}
                }

                // One slim line: the label, then one icon per layout. The
                // chosen one has the corner marks; clicking sets it for every
                // workspace.
                RowLayout {
                    id: layoutCol
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 5
                    spacing: 4

                    StyledText {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: Translation.tr("Layout")
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 11
                        font.letterSpacing: 1.5
                        font.capitalization: Font.AllUppercase
                        color: Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }

                    Repeater {
                        model: [
                            { id: "tile", icon: "dashboard", label: Translation.tr("Tile") },
                            { id: "scroll", icon: "view_week", label: Translation.tr("Scroll") },
                            { id: "master", icon: "view_quilt", label: Translation.tr("Master") },
                            { id: "monocle", icon: "crop_square", label: Translation.tr("Monocle") },
                            { id: "float", icon: "filter_none", label: Translation.tr("Float") }
                        ]
                        // the chosen layout is marked, the others flat until hovered
                        delegate: Rectangle {
                            id: btn
                            required property var modelData
                            required property int index
                            implicitWidth: 38
                            implicitHeight: 28
                            radius: Appearance.corner(2)
                            readonly property bool isSelected: layoutCard.current === modelData.id || (layoutCard.current === "default" && modelData.id === "tile")
                            readonly property color colInk: Appearance.colors.colPrimary

                            color: isSelected
                                ? ColorUtils.transparentize(colInk, btnMouse.containsMouse ? 0.8 : 0.88)
                                : ColorUtils.transparentize(Appearance.colors.colOnLayer0, btnMouse.containsMouse ? 0.92 : 1)

                            Behavior on color {
                                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                            }

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: btn.modelData.icon
                                iconSize: 18
                                fill: btn.isSelected ? 1 : 0
                                color: btn.isSelected ? btn.colInk : Appearance.colors.colOnLayer1
                            }
                            CornerMarks {
                                visible: btn.isSelected
                                arm: 6
                            }

                            MouseArea {
                                id: btnMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Quickshell.execDetached(["toren", "layout", "set", btn.modelData.id, "--workspace", "all"])
                            }

                            StyledToolTip {
                                extraVisibleCondition: btnMouse.containsMouse
                                text: btn.modelData.label
                            }
                        }
                    }
                }
            }

            PhoneRow {
                Layout.fillWidth: true
            }

            CenterWidgetGroup {
                Layout.alignment: Qt.AlignHCenter
                Layout.fillHeight: true
                Layout.fillWidth: true
            }
        }
    }

    ToggleDialog {
        shownPropertyString: "showAudioOutputDialog"
        dialog: VolumeDialog {
            isSink: true
        }
    }

    ToggleDialog {
        shownPropertyString: "showAudioInputDialog"
        dialog: VolumeDialog {
            isSink: false
        }
    }

    ToggleDialog {
        shownPropertyString: "showBluetoothDialog"
        dialog: BluetoothDialog {}
        onShownChanged: {
            if (!Bluetooth.defaultAdapter) return;
            if (!shown) {
                Bluetooth.defaultAdapter.discovering = false;
            } else {
                BluetoothStatus.enableAdapter();
                if (Bluetooth.defaultAdapter.enabled) {
                    Bluetooth.defaultAdapter.discovering = true;
                }
            }
        }
    }

    ToggleDialog {
        shownPropertyString: "showNightLightDialog"
        dialog: NightLightDialog {}
    }

    ToggleDialog {
        shownPropertyString: "showWifiDialog"
        dialog: WifiDialog {}
        onShownChanged: {
            if (!shown) return;
            Network.enableWifi();
            Network.rescanWifi();
        }
    }

    ToggleDialog {
        shownPropertyString: "showDnsDialog"
        dialog: DnsDialog {}
    }

    component ToggleDialog: Loader {
        id: toggleDialogLoader
        required property string shownPropertyString
        property alias dialog: toggleDialogLoader.sourceComponent
        readonly property bool shown: root[shownPropertyString]
        anchors.fill: parent

        onShownChanged: {
            if (shown) {
                toggleDialogLoader.active = true;
            } else if (item) {
                item.show = false;
            }
        }
        active: shown
        onLoaded: {
            item.radius = sidebarRightBackground.radius;
            item.dialogRadius = Appearance.corner(2);
        }
        onActiveChanged: {
            if (active) {
                item.show = true;
                item.forceActiveFocus();
            }
        }
        Connections {
            target: toggleDialogLoader.item
            function onDismiss() {
                toggleDialogLoader.item.show = false
                root[toggleDialogLoader.shownPropertyString] = false;
            }
            function onVisibleChanged() {
                if (!toggleDialogLoader.item.visible && !root[toggleDialogLoader.shownPropertyString]) toggleDialogLoader.active = false;
            }
        }
    }

    component LoaderedQuickPanelImplementation: Loader {
        id: quickPanelImplLoader
        required property string styleName
        Layout.alignment: item?.Layout.alignment ?? Qt.AlignHCenter
        Layout.fillWidth: item?.Layout.fillWidth ?? false
        visible: active
        active: Config.options.sidebar.quickToggles.style === styleName
        Connections {
            target: quickPanelImplLoader.item
            function onOpenAudioOutputDialog() {
                root.showAudioOutputDialog = true;
            }
            function onOpenAudioInputDialog() {
                root.showAudioInputDialog = true;
            }
            function onOpenBluetoothDialog() {
                root.showBluetoothDialog = true;
            }
            function onOpenNightLightDialog() {
                root.showNightLightDialog = true;
            }
            function onOpenWifiDialog() {
                root.showWifiDialog = true;
            }
            function onOpenDnsDialog() {
                root.showDnsDialog = true;
            }
        }
    }

    component HeaderButton: QuickToggleButton {
        id: headerButton
        baseWidth: 32
        baseHeight: 32
        clickedWidth: baseWidth + 6
        bounce: false
        buttonRadius: Appearance.corner(2)
        buttonRadiusPressed: buttonRadius
        colBackground: "transparent"
        colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.92)
        colBackgroundActive: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.86)

        Rectangle { // Edge
            anchors.fill: parent
            color: "transparent"
            radius: Appearance.corner(2)
            border.width: 1
            border.color: headerButton.hovered ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.4) : ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.84)
        }
    }

    component SystemButtonRow: Item {
        implicitHeight: 42

        Column {
            anchors {
                left: parent.left
                leftMargin: 2
                verticalCenter: parent.verticalCenter
            }
            spacing: 2
            StyledText {
                text: Translation.tr("Quick settings")
                font.pixelSize: Appearance.font.pixelSize.huge
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnLayer0
            }
            StyledText {
                text: DateTime.collapsedCalendarFormat
                font.family: Appearance.font.family.monospace
                font.pixelSize: 11
                color: Appearance.colors.colSubtext
            }
        }

        ButtonGroup {
            id: systemButtonsRow
            anchors {
                verticalCenter: parent.verticalCenter
                right: parent.right
            }
            color: "transparent"
            padding: 0
            spacing: 8

            HeaderButton {
                toggled: false
                buttonIcon: "restart_alt"
                onClicked: {
                    Quickshell.execDetached(["hyprctl", "reload"])
                    Quickshell.reload(true);
                }
                StyledToolTip {
                    text: Translation.tr("Reload Hyprland & Quickshell")
                }
            }
            HeaderButton {
                toggled: false
                buttonIcon: "settings"
                onClicked: {
                    GlobalStates.sidebarRightOpen = false;
                    // Toren has one settings panel: the Hub, on the desktop's page.
                    Quickshell.execDetached(["toren-shell", "hub", "open", "desktop-shell"]);
                }
                StyledToolTip {
                    text: Translation.tr("Settings")
                }
            }
            HeaderButton {
                toggled: false
                buttonIcon: "power_settings_new"
                onClicked: {
                    GlobalStates.sessionOpen = true;
                }
                StyledToolTip {
                    text: Translation.tr("Session")
                }
            }
        }
    }
}
