import QtQuick
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import ".."
import "../schema/PageRows.js" as PageRows

// Appearance: how the desktop looks. Colours and named looks, transparency and
// corners, the bar and the dock, side panels, fonts, the clocks, night light,
// popups, the sound theme and the screenshot selector.
// These are the desktop's own settings and apply at once (DesktopStore.qml);
// the two font rows are Toren's (shell.json) and wait for Save.
Item {
    id: pg
    property var hub

    readonly property string pTitle: I18n.tr("Appearance")
    readonly property string pEyebrow: I18n.tr("DESKTOP")
    readonly property string pBlurb: I18n.tr("Colours, corners, the bar and dock, side panels, fonts, clocks, popups and sounds.")
    function focusKey(k) { sp.focusKey(k) }

    readonly property var fontKeys: ["fontFamily", "fontSize"]
    // The desktop's values with the two font values added, for the one sheet.
    function withFonts(desktop, shell) {
        var out = Object.assign({}, desktop);
        for (var i = 0; i < pg.fontKeys.length; i++)
            out[pg.fontKeys[i]] = shell[pg.fontKeys[i]];
        return out;
    }
    readonly property var draft: pg.hub ? pg.withFonts(pg.hub.desktop.draft, pg.hub.draft) : ({})
    readonly property var defaults: pg.hub ? pg.withFonts(pg.hub.desktop.defaults, pg.hub.committed) : ({})

    // Installed font families, read live so the System font drawer offers exactly
    // what this machine can render.
    property var fontList: []
    readonly property var schema: PageRows.appearance.map(function (r) {
        return r.key === "fontFamily" ? Object.assign({}, r, { opts: [""].concat(pg.fontList), labels: { "": I18n.tr("Default") } }) : r;
    })
    Process {
        running: true
        command: ["bash", "-c", "fc-list : family | cut -d, -f1 | sort -u"]
        stdout: StdioCollector {
            onStreamFinished: pg.fontList = text.trim().split("\n").filter(function (x) { return x.length > 0; })
        }
    }

    // Named looks catalogue (shipped themes.json merged with ~/.config/toren/themes/*/theme.json).
    property var looksList: []
    property string currentLook: ""
    property string applyingLook: ""
    property string lookError: ""
    function refreshLooks() {
        looksProc.running = false;
        looksProc.running = true;
    }
    function applyLook(name) {
        // one at a time: starting another would kill the one being applied
        if (pg.applyingLook !== "") return;
        pg.lookError = "";
        pg.applyingLook = name;
        lookSetProc.command = ["toren-hubd", "look", "set", name];
        lookSetProc.running = false;
        lookSetProc.running = true;
    }
    function removeLook(name) {
        pg.lookError = "";
        lookRemoveProc.command = ["toren-hubd", "look", "remove", name];
        lookRemoveProc.running = false;
        lookRemoveProc.running = true;
    }
    Process {
        id: looksProc
        command: ["toren-hubd", "look", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var res = JSON.parse(this.text || "{}");
                    pg.looksList = Array.isArray(res.looks) ? res.looks : [];
                    pg.currentLook = res.current ? ("" + res.current) : "";
                } catch (e) {
                    pg.looksList = [];
                }
            }
        }
    }
    Process {
        id: lookSetProc
        stderr: StdioCollector {
            id: lookSetErr
        }
        onExited: function(code) {
            pg.applyingLook = "";
            if (code !== 0)
                pg.lookError = lookSetErr.text.trim() || I18n.tr("Could not apply look.");
            pg.refreshLooks();
        }
    }
    Process {
        id: lookRemoveProc
        stderr: StdioCollector {
            id: lookRemoveErr
        }
        onExited: function(code) {
            if (code !== 0)
                pg.lookError = lookRemoveErr.text.trim() || I18n.tr("Could not remove look.");
            pg.refreshLooks();
        }
    }
    Component.onCompleted: pg.refreshLooks()

    SchemaPage {
        id: sp
        anchors.fill: parent
        schema: pg.schema
        draft: pg.draft
        defaults: pg.defaults
        advanced: pg.hub ? pg.hub.advanced : true
        title: pg.pTitle
        eyebrow: pg.pEyebrow
        blurb: pg.hub && pg.hub.desktop.failure !== "" ? pg.hub.desktop.failure : pg.pBlurb
        query: pg.hub ? pg.hub.query : ""
        onEdited: (k, v) => {
            if (!pg.hub) return;
            if (pg.fontKeys.indexOf(k) >= 0) pg.hub.edit(k, v);
            else pg.hub.desktop.edit(k, v);
        }
        onPickRequested: (r) => { if (pg.hub) pg.hub.openPick(r); }

        SettingCard {
            id: looksCard
            anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
            width: sp.cardWidth
            title: I18n.tr("NAMED LOOKS")
            summary: pg.looksList.length + " " + I18n.tr("LOOKS")
            visible: sp.tab === "Theme" && pg.looksList.length > 0 && ((pg.hub ? pg.hub.query : "") === "")

            Grid {
                id: looksGrid
                width: parent.width
                columns: Math.max(2, Math.min(3, Math.floor(width / Tokens.px(240))))
                spacing: Tokens.s3
                readonly property real cellW: Math.floor((width - (columns - 1) * spacing) / columns)

                Repeater {
                    model: pg.looksList
                    LookCard {
                        required property var modelData
                        width: looksGrid.cellW
                        look: modelData
                        current: pg.currentLook === modelData.name
                        busy: pg.applyingLook === modelData.name
                        onApply: pg.applyLook(modelData.name)
                        onRemove: pg.removeLook(modelData.name)
                    }
                }
            }

            Text {
                visible: pg.lookError !== ""
                width: parent.width
                text: pg.lookError
                color: Tokens.err
                font.family: Tokens.ui
                font.pixelSize: Tokens.fSmall
                wrapMode: Text.WordWrap
            }
        }
    }
}
