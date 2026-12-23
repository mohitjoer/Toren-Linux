pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

WindowDialog {
    id: root
    backgroundHeight: 405 + (customOpen ? 84 : 0) + (Dns.error !== "" ? 32 : 0)
    onBackgroundHeightChanged: if (show) resize()

    property bool customOpen: Dns.provider === "custom"

    function applyCustom(text: string): void {
        Dns.set("custom", text.split(/[\s,]+/).filter(s => s !== ""));
    }

    Component.onCompleted: Dns.error = ""

    WindowDialogTitle {
        text: "DNS"
    }
    WindowDialogSeparator {
        visible: !Dns.busy
    }
    StyledIndeterminateProgressBar {
        visible: Dns.busy
        Layout.fillWidth: true
        Layout.topMargin: -8
        Layout.bottomMargin: -8
        Layout.leftMargin: -Appearance.insets.large
        Layout.rightMargin: -Appearance.insets.large
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: -15
        Layout.leftMargin: -Appearance.insets.large
        Layout.rightMargin: -Appearance.insets.large
        spacing: 0

        Repeater {
            model: [
                { provider: "dhcp", icon: "auto_awesome", detail: Translation.tr("Your network's own DNS") },
                { provider: "cloudflare", icon: "bolt", detail: "1.1.1.1" },
                { provider: "google", icon: "public", detail: "8.8.8.8" },
                { provider: "custom", icon: "edit", detail: Translation.tr("Type an address") }
            ]
            delegate: DialogListItem {
                id: item
                required property var modelData
                readonly property bool isCustom: modelData.provider === "custom"
                readonly property bool chosen: Dns.provider === modelData.provider
                Layout.fillWidth: true
                active: chosen
                enabled: !Dns.busy
                onClicked: {
                    if (isCustom) {
                        root.customOpen = true;
                        customField.forceActiveFocus();
                        return;
                    }
                    root.customOpen = false;
                    if (!chosen) Dns.set(modelData.provider, []);
                }

                contentItem: RowLayout {
                    anchors {
                        fill: parent
                        topMargin: item.verticalPadding
                        bottomMargin: item.verticalPadding
                        leftMargin: item.horizontalPadding
                        rightMargin: item.horizontalPadding
                    }
                    spacing: 12

                    MaterialSymbol {
                        text: item.modelData.icon
                        iconSize: Appearance.font.pixelSize.larger
                        color: item.chosen ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            Layout.fillWidth: true
                            text: Dns.labelFor(item.modelData.provider)
                            color: Appearance.colors.colOnSurfaceVariant
                            elide: Text.ElideRight
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: item.isCustom && item.chosen ? Dns.servers.join(", ") : item.modelData.detail
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                            elide: Text.ElideRight
                        }
                    }
                    MaterialSymbol {
                        visible: item.chosen
                        text: "check"
                        iconSize: Appearance.font.pixelSize.larger
                        color: Appearance.colors.colPrimary
                    }
                }
            }
        }
    }

    RowLayout {
        visible: root.customOpen
        Layout.fillWidth: true
        spacing: 8

        MaterialTextField {
            id: customField
            Layout.fillWidth: true
            enabled: !Dns.busy
            placeholderText: Translation.tr("DNS address")
            text: Dns.provider === "custom" ? Dns.servers.join(", ") : ""
            onAccepted: root.applyCustom(text)
        }
        DialogButton {
            enabled: !Dns.busy && customField.text.trim() !== ""
            buttonText: Translation.tr("Apply")
            onClicked: root.applyCustom(customField.text)
        }
    }

    StyledText {
        visible: Dns.error !== ""
        Layout.fillWidth: true
        text: Dns.error
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colError
    }

    Item {
        Layout.fillHeight: true
    }
    WindowDialogSeparator {}
    WindowDialogButtonRow {
        Item {
            Layout.fillWidth: true
        }
        DialogButton {
            buttonText: Translation.tr("Done")
            onClicked: root.dismiss()
        }
    }
}
