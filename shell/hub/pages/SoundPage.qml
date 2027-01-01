import QtQuick
import qs.Ui.Singletons
import ".."
import "../schema/PageRows.js" as PageRows

// Sound & notifications: the microphone, limits on loud volume, the sound
// theme, and how notifications and the volume popup show. They apply at once.
Item {
    id: pg
    property var hub

    // the card of its own is not a row; search finds it by this name
    function focusKey(k) { if (k === "micCard") sp.tab = "Sound"; else sp.focusKey(k); }

    SchemaPage {
        id: sp
        anchors.fill: parent
        anchors.leftMargin: Tokens.s6; anchors.rightMargin: Tokens.s6
        schema: PageRows.sound
        draft: pg.hub ? pg.hub.desktop.draft : ({})
        defaults: pg.hub ? pg.hub.desktop.defaults : ({})
        title: I18n.tr("Sound & notifications")
        blurb: pg.hub && pg.hub.desktop.failure !== "" ? pg.hub.desktop.failure : I18n.tr("Microphone, volume limits and pop-ups")
        query: pg.hub ? pg.hub.query : ""
        onEdited: (k, v) => { if (pg.hub) pg.hub.desktop.edit(k, v); }

        // loaded only where it shows, as it follows the sound devices
        Loader {
            anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
            width: sp.cardWidth
            active: sp.tab === "Sound" && (pg.hub ? pg.hub.query : "") === ""
            visible: active
            sourceComponent: MicCard {}
        }
    }
}
