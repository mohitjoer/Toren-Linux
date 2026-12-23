import QtQuick
import QtQuick.Effects
import qs.modules.common

Rectangle {
    id: root

    // No card of its own: the tiles sit straight on the panel.
    color: "transparent"

    signal openAudioOutputDialog()
    signal openAudioInputDialog()
    signal openBluetoothDialog()
    signal openNightLightDialog()
    signal openWifiDialog()
    signal openDnsDialog()
}
