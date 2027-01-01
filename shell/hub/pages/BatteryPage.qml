import QtQuick
import qs.Ui.Singletons
import ".."
import "../schema/PageRows.js" as PageRows

// Battery: how it is doing, the charge limit, the warnings and what happens
// when it is nearly empty. They apply at once.
Item {
    id: pg
    property var hub

    // the card of its own is not a row; search finds it by this name
    function focusKey(k) { if (k !== "batteryCard") sp.focusKey(k); }

    SchemaPage {
        id: sp
        anchors.fill: parent
        anchors.leftMargin: Tokens.s6; anchors.rightMargin: Tokens.s6
        schema: PageRows.battery.map(function (r) {
            return r.key === "toren.chargeLimit" && pg.hub ? Object.assign({}, r, { error: pg.hub.desktop.chargeError }) : r;
        })
        draft: pg.hub ? pg.hub.desktop.draft : ({})
        defaults: pg.hub ? pg.hub.desktop.defaults : ({})
        title: I18n.tr("Battery")
        blurb: pg.hub && pg.hub.desktop.failure !== "" ? pg.hub.desktop.failure : I18n.tr("Health, charge limit and warnings")
        query: pg.hub ? pg.hub.query : ""
        onEdited: (k, v) => { if (pg.hub) pg.hub.desktop.edit(k, v); }

        BatteryCard {
            anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
            width: sp.cardWidth
            visible: present && (pg.hub ? pg.hub.query : "") === ""
            twelveHour: pg.hub ? pg.hub.desktop.draft["time.format"] === "12-hour" : false
        }
    }
}
