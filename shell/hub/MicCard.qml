pragma ComponentBehavior: Bound

import QtQuick
import qs.Ui
import qs.Ui.Singletons
import qs.Services as Svc

// The microphone, on General's Alerts & sound tab: how loud others hear you,
// on or off, and which one when there is more than one. It is live system
// state that PipeWire keeps, so there is nothing here to save. Reading the
// volume does not open the microphone.
SettingCard {
    id: card

    readonly property var mic: Svc.Audio.source
    // Without a microphone PipeWire may name another kind of node as the source.
    readonly property var audio: Svc.Audio.isInput(card.mic) ? card.mic.audio : null
    // the virtual one of a noise remover, say, whose volume cannot be set here
    readonly property bool elsewhere: card.audio === null && Svc.Audio.inputs.length > 0
    readonly property int level: card.audio ? Math.round((card.audio.volume || 0) * 100) : 0

    title: I18n.tr("MICROPHONE")
    collapsible: false

    function setLevel(percent) {
        if (card.audio && isFinite(percent))
            card.audio.volume = Math.max(0, Math.min(100, Math.round(percent))) / 100;
    }

    SettingRow {
        anchors.left: parent.left; anchors.right: parent.right
        visible: card.audio === null
        height: visible ? implicitHeight : 0
        label: card.elsewhere ? I18n.tr("Another app's microphone") : I18n.tr("No microphone found")
        desc: card.elsewhere ? I18n.tr("Set its volume in that app, or use a microphone below.") : I18n.tr("Connect one and it shows here.")
    }
    SettingRow {
        anchors.left: parent.left; anchors.right: parent.right
        visible: card.audio !== null
        height: visible ? implicitHeight : 0
        label: I18n.tr("Volume")
        desc: I18n.tr("How loud others hear you")
        value: "" + card.level
        unit: "%"
        editableValue: true
        onValueCommitted: text => card.setLevel(parseFloat(text))
        controlWidth: Math.min(Tokens.px(240), card.width * 0.35)
        Slid {
            anchors.left: parent.left; anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            // another program can set it above 100
            value: Math.min(100, card.level)
            onModified: v => card.setLevel(v)
        }
    }
    SettingRow {
        anchors.left: parent.left; anchors.right: parent.right
        divider: true
        visible: card.audio !== null
        height: visible ? implicitHeight : 0
        label: I18n.tr("On")
        desc: I18n.tr("Off mutes the microphone in use")
        controlWidth: Tokens.px(60)
        Sw {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            on: card.audio !== null && !card.audio.muted
            onToggled: v => { if (card.audio) card.audio.muted = !v; }
        }
    }
    Repeater {
        model: Svc.Audio.inputs.length > (card.audio ? 1 : 0) ? Svc.Audio.inputs : []
        SettingRow {
            id: input
            required property var modelData
            readonly property bool used: card.mic === modelData
            anchors.left: parent ? parent.left : undefined
            anchors.right: parent ? parent.right : undefined
            divider: true
            label: Svc.Audio.nodeLabel(modelData)
            desc: used ? I18n.tr("In use") : ""
            controlWidth: useBtn.visible ? useBtn.width : 0
            Btn {
                id: useBtn
                visible: !input.used
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: I18n.tr("Use")
                onAct: Svc.Audio.setInput(input.modelData)
            }
        }
    }
}
