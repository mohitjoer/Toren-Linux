import QtQuick

QtObject {
    required property var lastIpcObject
    readonly property string ssid: lastIpcObject.ssid
    readonly property string bssid: lastIpcObject.bssid
    readonly property int strength: lastIpcObject.strength
    readonly property int frequency: lastIpcObject.frequency
    readonly property bool active: lastIpcObject.active
    readonly property string security: lastIpcObject.security
    readonly property bool isSecure: security.length > 0
    // Asks for a username as well: companies, universities
    readonly property bool isEnterprise: security.includes("802.1X")

    property bool askingPassword: false
    // Why the last sign-in did not work; empty when it did
    property string loginError: ""
}
