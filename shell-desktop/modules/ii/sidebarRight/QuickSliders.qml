import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.UPower

Rectangle {
    id: root

    property var screen: root.QsWindow.window?.screen
    property var brightnessMonitor: Brightness.getMonitorForScreen(screen)

    implicitWidth: contentItem.implicitWidth + root.horizontalPadding * 2
    implicitHeight: contentItem.implicitHeight + root.verticalPadding * 2
    color: "transparent"
    property real verticalPadding: 0
    property real horizontalPadding: 2

    Column {
        id: contentItem
        spacing: 0
        anchors {
            fill: parent
            leftMargin: root.horizontalPadding
            rightMargin: root.horizontalPadding
            topMargin: root.verticalPadding
            bottomMargin: root.verticalPadding
        }

        Loader {
            anchors {
                left: parent.left
                right: parent.right
            }
            visible: active
            active: Config.options.sidebar.quickSliders.showBrightness
            sourceComponent: QuickSlider {
                materialSymbol: "light_mode"
                // Below the 0.3 mark the slider dims with gamma instead, where that works.
                readonly property real gammaPart: Hyprsunset.gammaSupported ? 0.3 : 0
                stopIndicatorValues: Hyprsunset.gamma !== 100 && root.brightnessMonitor?.brightness !== 0 ? [gammaPart + root.brightnessMonitor?.brightness * (1 - gammaPart)] : []
                level: Hyprsunset.gamma === 100? gammaPart + root.brightnessMonitor?.brightness * (1 - gammaPart) : (Hyprsunset.gamma - Hyprsunset.gammaLowerLimit) / (100 - Hyprsunset.gammaLowerLimit) * 0.3
                valueText: Hyprsunset.gamma === 100 ? `${Math.round((root.brightnessMonitor?.brightness ?? 0) * 100)}%` : `${Translation.tr("Gamma")} ${Math.round(Hyprsunset.gamma)}%`
                onMoved: value => {
                    if (value >= gammaPart) {
                        root.brightnessMonitor.setBrightness((value - gammaPart) / (1 - gammaPart));
                        if (Hyprsunset.gamma !== 100) {
                            Hyprsunset.setGamma(100);
                        }
                    } else {
                        // 0 - 0.3 gamma
                        if (root.brightnessMonitor.brightness !== 0) {
                            root.brightnessMonitor.setBrightness(0);
                        }
                        Hyprsunset.setGamma((value / 0.3 * (100 - Hyprsunset.gammaLowerLimit) + Hyprsunset.gammaLowerLimit));
                    }
                }
            }
        }

        Loader {
            anchors {
                left: parent.left
                right: parent.right
            }
            visible: active
            active: Config.options.sidebar.quickSliders.showVolume
            sourceComponent: QuickSlider {
                materialSymbol: Audio.sink?.audio?.muted ? "volume_off" : "volume_up"
                // no sink until PipeWire has an output (a VM, early login)
                level: Audio.sink?.audio?.volume ?? 0
                onMoved: value => {
                    if (Audio.sink?.audio)
                        Audio.sink.audio.volume = value
                }
            }
        }

        Loader {
            anchors {
                left: parent.left
                right: parent.right
            }
            visible: active
            active: Config.options.sidebar.quickSliders.showMic
            sourceComponent: QuickSlider {
                materialSymbol: "mic"
                level: Audio.source?.audio?.volume ?? 0
                onMoved: value => {
                    if (Audio.source?.audio)
                        Audio.source.audio.volume = value
                }
            }
        }
    }

    component QuickSlider: RowLayout {
        id: quickSlider
        required property string materialSymbol
        property real level: 0
        property string valueText: `${Math.round(level * 100)}%`
        property alias stopIndicatorValues: slider.stopIndicatorValues
        signal moved(real value)
        spacing: 12

        MaterialSymbol {
            iconSize: 18
            color: Appearance.colors.colOnLayer1
            text: quickSlider.materialSymbol
        }
        StyledSlider {
            id: slider
            Layout.fillWidth: true
            implicitHeight: 26
            configuration: StyledSlider.Configuration.S
            trackColor: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.9)
            stopIndicatorValues: []
            value: quickSlider.level
            tooltipContent: quickSlider.valueText
            onMoved: quickSlider.moved(value)

            // One slim line, filled up to the value, with a round handle
            background: Item {
                width: slider.width
                height: slider.height

                Rectangle {
                    x: slider.leftPadding
                    anchors.verticalCenter: parent.verticalCenter
                    width: slider.effectiveDraggingWidth
                    height: 4
                    radius: Appearance.corner(2)
                    color: slider.trackColor
                }
                Rectangle {
                    x: slider.leftPadding
                    anchors.verticalCenter: parent.verticalCenter
                    width: slider.visualPosition * slider.effectiveDraggingWidth
                    height: 4
                    radius: Appearance.corner(2)
                    color: Appearance.colors.colPrimary
                }
                Repeater {
                    model: slider.stopIndicatorValues
                    Rectangle {
                        required property real modelData
                        x: slider.leftPadding + modelData * slider.effectiveDraggingWidth - 1
                        y: parent.height - height
                        width: 3
                        height: 3
                        radius: Appearance.corner(2)
                        color: Appearance.colors.colSubtext
                    }
                }
            }
            handle: Rectangle {
                x: slider.leftPadding + slider.visualPosition * slider.effectiveDraggingWidth - width / 2
                anchors.verticalCenter: parent.verticalCenter
                width: height
                height: slider.pressed || slider.hovered ? 16 : 14
                radius: Appearance.corner(height / 2)
                color: Appearance.colors.colPrimary
                Behavior on height {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                StyledToolTip {
                    extraVisibleCondition: slider.pressed
                    text: slider.tooltipContent
                }
            }
        }
        StyledText {
            Layout.minimumWidth: 36
            horizontalAlignment: Text.AlignRight
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
            text: quickSlider.valueText
        }
    }
}
