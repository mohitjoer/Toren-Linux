import QtQuick
import qs.Ui
import qs.Ui.Singletons
import "lib/store.js" as StoreLogic

// One product, in the three shapes the store lists it in: a wide card on a
// category or search page, an upright tile on the home shelves, and a full-width
// row in the library. Each says what it is, where it comes from, and the one
// action that applies now. The card opens the product page; the button installs
// without leaving the list.
Rectangle {
    id: card

    required property var item
    property string layout: "card"      // card | tile | row
    property bool focusVisible: false
    property string busyKey: ""
    property string installStage: ""
    property string installErrorKey: ""
    property bool reducedMotion: false
    property bool showSource: true      // off where every card would say the same

    signal activated()
    signal installRequested()

    readonly property bool tile: layout === "tile"
    readonly property bool row: layout === "row"
    readonly property bool pictured: !row && StoreLogic.hasPicture(item)
    readonly property int iconSize: tile ? 64 : (row ? 40 : 52)
    readonly property string key: StoreLogic.itemKey(item)
    readonly property bool busy: busyKey !== "" && busyKey === key
    readonly property bool failed: !busy && installErrorKey !== "" && installErrorKey === key
    readonly property string action: StoreLogic.primaryAction(item)
    readonly property bool actionable: ["INSTALL", "UPDATE", "APPLY"].indexOf(action) >= 0
    readonly property bool blocked: StoreLogic.isUnavailable(item) || StoreLogic.isDownloadPaused(item)

    radius: Tokens.radiusCard
    color: hover.hovered ? Qt.tint(Tokens.paperLift, Tokens.tint10) : Qt.tint(Tokens.paperLift, Tokens.tint5)
    border.width: Tokens.border
    border.color: card.focusVisible ? Tokens.bone : (hover.hovered ? Tokens.line : Tokens.lineSoft)
    clip: true
    Behavior on color { ColorAnimation { duration: Tokens.snap } }

    Accessible.role: Accessible.Button
    Accessible.name: StoreLogic.displayName(item)
    Accessible.description: String(item && item.summary || "")
    Accessible.onPressAction: card.activated()

    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    // The button sits on the card and both see the press, so a press on the
    // button is left to the button. Decided on the way down: by the release the
    // install has started and the button is already gone.
    TapHandler {
        id: tap
        property bool onButton: false
        onPressedChanged: if (pressed)
            onButton = actionBtn.visible && actionBtn.contains(actionBtn.mapFromItem(card, point.position))
        onTapped: if (!onButton) card.activated()
    }

    ProductCover {
        id: icon
        x: card.pictured ? Tokens.s2 : Tokens.s4
        y: card.pictured ? Tokens.s2 : (card.row ? Math.round((card.height - height) / 2) : Tokens.s4)
        width: card.pictured ? card.width - 2 * x : card.iconSize
        height: card.pictured ? card.height - (card.tile ? 108 : 104) : card.iconSize
        item: card.item
        opacity: card.blocked ? 0.45 : 1
    }

    Column {
        id: words
        x: card.tile || card.pictured ? Tokens.s4 : icon.x + icon.width + Tokens.s4
        y: card.tile || card.pictured ? icon.y + icon.height + Tokens.s3 : (card.row ? Math.round((card.height - height) / 2) : icon.y)
        width: card.row ? Math.round(card.width * 0.5) : card.width - x - Tokens.s4
        spacing: card.row ? 1 : Tokens.s1

        Text {
            width: parent.width
            text: StoreLogic.displayName(card.item)
            textFormat: Text.PlainText
            color: Tokens.ink
            font.family: Tokens.ui
            font.pixelSize: Tokens.fRow
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: String(card.item && (card.item.summary || card.item.description) || "")
            textFormat: Text.PlainText
            color: Tokens.inkDim
            font.family: Tokens.ui
            font.pixelSize: Tokens.fSmall
            wrapMode: Text.Wrap
            maximumLineCount: card.row || card.pictured ? 1 : 2
            elide: Text.ElideRight
        }
    }

    Item {
        x: card.row ? words.x + words.width + Tokens.s4 : words.x
        y: card.row ? Math.round((card.height - height) / 2) : card.height - height - Tokens.s3
        width: card.width - x - Tokens.s4
        height: 26

        Text {
            anchors { left: parent.left; right: stateText.visible ? stateText.left : actionBtn.left; rightMargin: Tokens.s2; verticalCenter: parent.verticalCenter }
            visible: card.showSource
            text: [I18n.tr(StoreLogic.sourceLabel(card.item)),
                card.row && card.item ? String(card.item.installedVersion || card.item.version || "") : ""].filter(Boolean).join("  ·  ")
            color: Tokens.inkFaint
            font.family: Tokens.ui
            font.pixelSize: Tokens.fMicro
            elide: Text.ElideRight
        }
        Text {
            id: stateText
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            visible: card.busy || card.failed || !card.actionable
            text: Tokens.sentence(I18n.tr(card.busy ? card.installStage
                    : (card.failed ? "FAILED" : (StoreLogic.statusTag(card.item) || card.action))))
            color: card.failed ? Tokens.alert : (card.busy ? Tokens.ink : Tokens.inkDim)
            font.family: Tokens.ui
            font.pixelSize: Tokens.fMicro
            font.weight: Font.Medium
        }
        Btn {
            id: actionBtn
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            visible: !stateText.visible
            compact: true
            implicitHeight: 26
            text: I18n.tr(card.action)
            primary: card.action === "UPDATE"
            armed: card.busyKey === ""
            onAct: card.installRequested()
            Accessible.role: Accessible.Button
            Accessible.name: text + " " + StoreLogic.displayName(card.item)
            Accessible.onPressAction: if (armed) card.installRequested()
        }
    }

    ProgressLine {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        visible: card.busy
        stage: card.installStage
        reducedMotion: card.reducedMotion
    }
}
