import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.services.network
import QtQuick
import QtQuick.Layouts

DialogListItem {
    id: root
    required property WifiAccessPoint wifiNetwork
    readonly property bool saved: Network.isSaved(wifiNetwork?.ssid ?? "")
    readonly property bool sharing: wifiNetwork !== null && Network.sharedSsid !== "" && Network.sharedSsid === wifiNetwork.ssid
    enabled: !(Network.wifiConnectTarget === root.wifiNetwork && !wifiNetwork?.active)

    active: (wifiNetwork?.askingPassword || wifiNetwork?.active) ?? false
    onClicked: {
        Network.connectToWifiNetwork(wifiNetwork);
    }

    contentItem: ColumnLayout {
        anchors {
            fill: parent
            topMargin: root.verticalPadding
            bottomMargin: root.verticalPadding
            leftMargin: root.horizontalPadding
            rightMargin: root.horizontalPadding
        }
        spacing: 0

        RowLayout {
            // Name
            spacing: 10
            MaterialSymbol {
                iconSize: Appearance.font.pixelSize.larger
                property int strength: root.wifiNetwork?.strength ?? 0
                text: strength > 80 ? "signal_wifi_4_bar" : strength > 60 ? "network_wifi_3_bar" : strength > 40 ? "network_wifi_2_bar" : strength > 20 ? "network_wifi_1_bar" : "signal_wifi_0_bar"
                color: Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                Layout.fillWidth: true
                color: Appearance.colors.colOnSurfaceVariant
                elide: Text.ElideRight
                text: root.wifiNetwork?.ssid ?? Translation.tr("Unknown")
                textFormat: Text.PlainText
            }
            RippleButton {
                id: shareButton
                visible: Network.canShare(root.wifiNetwork?.ssid ?? "")
                implicitWidth: 28
                implicitHeight: 28
                Layout.topMargin: -6
                Layout.bottomMargin: -6
                toggled: root.sharing
                onClicked: root.sharing ? Network.stopSharing() : Network.sharePassword(root.wifiNetwork.ssid)
                contentItem: MaterialSymbol {
                    horizontalAlignment: Text.AlignHCenter
                    text: "qr_code_2"
                    iconSize: Appearance.font.pixelSize.larger
                    color: root.sharing ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurfaceVariant
                }
                StyledToolTip {
                    text: Translation.tr("Show and share the password")
                }
            }
            MaterialSymbol {
                visible: (root.wifiNetwork?.isSecure || root.wifiNetwork?.active) ?? false
                text: root.wifiNetwork?.active ? "check" : Network.wifiConnectTarget === root.wifiNetwork ? "settings_ethernet" : root.saved ? "lock_open" : "lock"
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnSurfaceVariant
            }
        }

        ColumnLayout { // Password
            id: passwordPrompt
            Layout.topMargin: 8
            visible: root.wifiNetwork?.askingPassword ?? false
            readonly property bool enterprise: root.wifiNetwork?.isEnterprise ?? false
            property string method: "peap"
            function submit() {
                if (enterprise)
                    Network.signIn(root.wifiNetwork, usernameField.text, passwordField.text, method, serverField.text);
                else
                    Network.changePassword(root.wifiNetwork, passwordField.text);
            }

            StyledText {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.wifiNetwork?.loginError ?? ""
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colError
            }

            MaterialTextField {
                id: usernameField
                Layout.fillWidth: true
                visible: passwordPrompt.enterprise
                placeholderText: Translation.tr("Username")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                onAccepted: passwordField.forceActiveFocus()
            }

            MaterialTextField {
                id: passwordField
                Layout.fillWidth: true
                placeholderText: Translation.tr("Password")

                // Password
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData

                onAccepted: passwordPrompt.submit()
            }

            MaterialTextField {
                id: serverField
                Layout.fillWidth: true
                visible: passwordPrompt.enterprise
                placeholderText: Translation.tr("Server name (recommended)")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                onAccepted: passwordPrompt.submit()
            }
            StyledText {
                Layout.fillWidth: true
                visible: passwordPrompt.enterprise && serverField.text.trim() === ""
                text: Translation.tr("Without the server name, a fake network with this name could read your password. Your IT department has it.")
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            RowLayout {
                Layout.fillWidth: true

                DialogButton { // Most networks use PEAP; a click changes to the other
                    visible: passwordPrompt.enterprise
                    buttonText: passwordPrompt.method === "peap" ? "PEAP" : "TTLS"
                    onClicked: passwordPrompt.method = passwordPrompt.method === "peap" ? "ttls" : "peap"
                    StyledToolTip {
                        text: Translation.tr("Sign-in type. Most networks use PEAP")
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                DialogButton {
                    buttonText: Translation.tr("Cancel")
                    onClicked: {
                        root.wifiNetwork.askingPassword = false;
                    }
                }

                DialogButton {
                    buttonText: Translation.tr("Connect")
                    enabled: passwordField.text !== "" && (!passwordPrompt.enterprise || usernameField.text.trim() !== "")
                    onClicked: passwordPrompt.submit()
                }
            }
        }

        Loader { // Saved password, with a code a phone can scan
            Layout.fillWidth: true
            Layout.topMargin: active ? 12 : 0
            active: root.sharing
            visible: active
            sourceComponent: MouseArea { // a click in here must not reconnect
                implicitHeight: share.implicitHeight
                ColumnLayout {
                    id: share
                    anchors.fill: parent
                    property bool revealed: false
                    property bool copied: false
                    spacing: 10

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        visible: Network.sharedQr !== ""
                        implicitWidth: 180
                        implicitHeight: 180
                        color: "white" // cameras need dark on light in every theme
                        Image {
                            anchors.fill: parent
                            source: Network.sharedQr
                            smooth: false
                            fillMode: Image.PreserveAspectFit
                            cache: false
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        visible: Network.sharedQr !== "" || Network.sharedFailed
                        text: Network.sharedFailed ? Translation.tr("The saved password could not be read") : Translation.tr("Scan with a phone's camera to join")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colSubtext
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: Network.sharedPassword !== ""
                        spacing: 4
                        StyledText {
                            Layout.fillWidth: true
                            text: share.revealed ? Network.sharedPassword : "•".repeat(10)
                            textFormat: Text.PlainText
                            wrapMode: Text.WrapAnywhere
                            font.family: Appearance.font.family.monospace
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                        DialogButton {
                            buttonText: share.revealed ? Translation.tr("Hide") : Translation.tr("Show")
                            onClicked: share.revealed = !share.revealed
                        }
                        DialogButton {
                            buttonText: share.copied ? Translation.tr("Copied") : Translation.tr("Copy")
                            onClicked: {
                                Network.copySharedPassword();
                                share.copied = true;
                            }
                        }
                    }
                }
            }
        }

        ColumnLayout { // Public wifi login page
            id: publicWifiPortal
            Layout.topMargin: 8
            visible: (root.wifiNetwork?.active && (root.wifiNetwork?.security ?? "").trim().length === 0) ?? false

            RowLayout {
                DialogButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Open network portal")
                    colBackground: Appearance.colors.colLayer4
                    colBackgroundHover: Appearance.colors.colLayer4Hover
                    colRipple: Appearance.colors.colLayer4Active
                    onClicked: {
                        Network.openPublicWifiPortal()
                        GlobalStates.sidebarRightOpen = false
                    }
                }
            }
        }

        Item {
            Layout.fillHeight: true
        }
    }
}
