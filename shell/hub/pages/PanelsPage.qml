import QtQuick
import qs.Ui.Singletons
import ".."
import "../schema/PageRows.js" as PageRows

// Bar & panels: where the bar stands, its design and what is on it, the dock,
// and the side panels. All of them are the desktop's own
// settings and apply at once (DesktopStore.qml).
Item {
    id: pg
    property var hub

    function focusKey(k) { sp.focusKey(k) }

    SchemaPage {
        id: sp
        anchors.fill: parent
        schema: PageRows.panels
        draft: pg.hub ? pg.hub.desktop.draft : ({})
        defaults: pg.hub ? pg.hub.desktop.defaults : ({})
        title: I18n.tr("Bar & panels")
        blurb: pg.hub && pg.hub.desktop.failure !== "" ? pg.hub.desktop.failure : I18n.tr("The bar and what is on it, the dock and the side panels")
        query: pg.hub ? pg.hub.query : ""
        onEdited: (k, v) => { if (pg.hub) pg.hub.desktop.edit(k, v); }
    }
}
