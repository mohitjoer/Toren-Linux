pragma ComponentBehavior: Bound

import QtQuick
import qs.Ui
import qs.Ui.Singletons

// A card of the desktop's own settings (DesktopStore.qml) for a page that
// draws its other cards by hand: Keyboard & mouse, Default apps. It takes rows
// of schema/PageRows.js and knows switches, numbers and text. Changes apply
// at once, unlike a page that waits for Save, so the first row may say so.
SettingCard {
    id: card

    property var hub
    property var rows: []
    readonly property var draft: card.hub ? card.hub.desktop.draft : ({})
    readonly property var defaults: card.hub ? card.hub.desktop.defaults : ({})

    function passes(r) {
        for (var k in (r.when || {}))
            if (r.when[k].indexOf(card.draft[k]) < 0) return false;
        return true;
    }
    function edit(r, v) { if (card.hub) card.hub.desktop.edit(r.key, v); }
    function editNumber(r, text) {
        var n = Math.round(Number(String(text).replace(",", ".")));
        if (!isNaN(n)) card.edit(r, Math.max(r.from, Math.min(r.to, n)));
    }

    Repeater {
        model: card.rows
        SettingRow {
            id: srow
            required property var modelData
            required property int index
            readonly property var r: modelData
            readonly property var now: card.draft[r.key]
            visible: card.passes(r)
            anchors.left: parent.left; anchors.right: parent.right
            divider: index > 0
            label: I18n.tr(r.label)
            desc: I18n.tr(r.desc || "")
            eg: r.eg || ""
            editableValue: r.ctl === "step"
            value: r.ctl === "step" && now !== undefined ? String(now) : ""
            unit: r.unit || ""
            footH: r.ctl === "text" ? 32 : 0
            controlWidth: r.ctl === "step" ? 58 : 54
            changed: now !== undefined && now !== card.defaults[r.key]
            def: r.ctl === "sw" ? (card.defaults[r.key] ? "ON" : "OFF") : String(card.defaults[r.key])
            onValueCommitted: text => card.editNumber(r, text)
            onResetRequested: card.edit(r, card.defaults[r.key])

            Loader {
                anchors.fill: parent
                sourceComponent: srow.r.ctl === "sw" ? swC : srow.r.ctl === "step" ? stepC : textC
            }
            Component {
                id: swC
                Item {
                    Sw {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        on: !!srow.now
                        onToggled: v => card.edit(srow.r, v)
                    }
                }
            }
            Component {
                id: stepC
                Item {
                    Step {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        from: srow.r.from; to: srow.r.to
                        value: Number(srow.now) || 0
                        onModified: v => card.edit(srow.r, v)
                    }
                }
            }
            Component {
                id: textC
                Rectangle {
                    color: "transparent"
                    radius: Tokens.radius
                    border.width: field.activeFocus ? 2 : Tokens.border
                    border.color: field.activeFocus ? Tokens.ink : Tokens.line
                    TextInput {
                        id: field
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        verticalAlignment: Text.AlignVCenter
                        clip: true
                        color: Tokens.ink
                        font.family: Tokens.ui; font.pixelSize: 12
                        selectByMouse: true
                        onTextEdited: card.edit(srow.r, text)
                        Binding {
                            target: field; property: "text"
                            value: srow.now === undefined ? "" : String(srow.now)
                            when: !field.activeFocus
                            restoreMode: Binding.RestoreNone
                        }
                    }
                }
            }
        }
    }
}
