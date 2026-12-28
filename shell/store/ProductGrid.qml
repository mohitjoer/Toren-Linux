import QtQuick
import qs.Ui.Singletons
import "lib/store.js" as StoreLogic

// The browse surface: a scannable, scrolling grid of product tiles. Selection
// is driven from the app (arrow keys move it in two dimensions, a tap opens the
// product page) and is only drawn while the keyboard is what moves it.
FocusScope {
    id: grid

    property var items: []
    property string selectedKey: ""
    property bool reducedMotion: false

    property string busyKey: ""
    property string installStage: ""
    property string installErrorKey: ""
    property bool keyboardNav: false
    property bool list: false           // the library: one full-width row each
    property bool mixed: true           // products of several categories at once

    signal installRequested(var item)
    signal selectionRequested(var item)
    signal activated(var item)

    activeFocusOnTab: true

    // Three across the store's own window, more on a wide one: a card needs
    // about 340px for a two-line description to be worth reading.
    readonly property int columns: grid.list ? 1 : Math.max(1, Math.floor(view.width / 330))
    readonly property real cellW: Math.floor(view.width / grid.columns)
    readonly property bool pictures: !grid.list && grid.items.length > 0 && grid.items.every(item => StoreLogic.hasPicture(item))
    readonly property real cellH: grid.list ? 72 : (grid.pictures ? Math.round(grid.cellW * 0.56) + 104 : 134)
    readonly property int gap: grid.list ? Tokens.s1 : Tokens.s3
    property alias contentY: view.contentY
    property bool restoring: false

    function positionFor(key) {
        for (var i = 0; i < items.length; i++)
            if (StoreLogic.itemKey(items[i]) === key)
                return i;
        return -1;
    }

    function select(index) {
        if (items.length === 0)
            return;
        var bounded = Math.max(0, Math.min(items.length - 1, index));
        selectionRequested(items[bounded]);
    }

    function moveBy(delta) {
        select(Math.max(0, positionFor(selectedKey)) + delta);
    }

    function scrollToSelected() {
        var index = positionFor(selectedKey);
        if (index >= 0)
            view.positionViewAtIndex(index, GridView.Contain);
    }

    // set the scroll position without the smooth Behavior, so a context restore
    // lands exactly where it was saved instead of animating toward it.
    function restoreOffset(offset) {
        var maximum = Math.max(0, view.contentHeight - view.height);
        grid.restoring = true;
        view.contentY = Math.max(0, Math.min(maximum, Number(offset) || 0));
        grid.restoring = false;
    }

    // the selected card's icon in grid-local coordinates, so the product page
    // can grow from the exact icon the user opened.
    function cellRectFor(key) {
        var index = positionFor(key);
        if (index < 0)
            return Qt.rect(0, 0, 0, 0);
        var row = Math.floor(index / grid.columns);
        var col = index % grid.columns;
        if (grid.pictures)
            return Qt.rect(view.x + col * grid.cellW + grid.gap / 2 + Tokens.s2,
                           row * grid.cellH - view.contentY + grid.gap / 2 + Tokens.s2,
                           grid.cellW - grid.gap - 2 * Tokens.s2, grid.cellH - grid.gap - 104);
        var size = grid.list ? 40 : 52;
        return Qt.rect(view.x + col * grid.cellW + grid.gap / 2 + Tokens.s4,
                       row * grid.cellH - view.contentY + (grid.list ? (grid.cellH - size) / 2 : grid.gap / 2 + Tokens.s4),
                       size, size);
    }

    onSelectedKeyChanged: Qt.callLater(grid.scrollToSelected)

    Keys.onPressed: event => {
        var cols = grid.columns;
        if (event.key === Qt.Key_Left)
            grid.moveBy(-1);
        else if (event.key === Qt.Key_Right)
            grid.moveBy(1);
        else if (event.key === Qt.Key_Up)
            grid.moveBy(-cols);
        else if (event.key === Qt.Key_Down)
            grid.moveBy(cols);
        else if (event.key === Qt.Key_Home)
            grid.select(0);
        else if (event.key === Qt.Key_End)
            grid.select(grid.items.length - 1);
        else if (event.key === Qt.Key_PageUp)
            grid.moveBy(-cols * 3);
        else if (event.key === Qt.Key_PageDown)
            grid.moveBy(cols * 3);
        else
            return;
        grid.keyboardNav = true;
        event.accepted = true;
    }

    GridView {
        id: view
        objectName: "toren-store-grid-view"
        anchors {
            fill: parent
            leftMargin: Tokens.s5 - grid.gap / 2
            rightMargin: Tokens.s5 - grid.gap / 2
        }
        bottomMargin: Tokens.s4
        clip: true
        model: grid.items
        cellWidth: grid.cellW
        cellHeight: grid.cellH
        cacheBuffer: Math.ceil(grid.cellH * 3)
        keyNavigationEnabled: false
        boundsBehavior: Flickable.StopAtBounds

        Behavior on contentY {
            enabled: !grid.reducedMotion && !grid.restoring && !view.dragging && !view.flicking
            NumberAnimation { duration: Tokens.move; easing.type: Tokens.ease }
        }
        // The pointer takes over only when it really moves: cards sliding under a
        // resting one report new points too.
        HoverHandler {
            property point last: Qt.point(-1, -1)
            onPointChanged: {
                const at = point.scenePosition;
                if (at.x === last.x && at.y === last.y)
                    return;
                last = Qt.point(at.x, at.y);
                grid.keyboardNav = false;
            }
        }

        delegate: Item {
            id: cell
            required property var modelData
            width: grid.cellW
            height: grid.cellH

            ProductCard {
                anchors { fill: parent; margins: grid.gap / 2 }
                item: cell.modelData
                layout: grid.list ? "row" : "card"
                focusVisible: grid.activeFocus && grid.keyboardNav
                        && StoreLogic.itemKey(cell.modelData) === grid.selectedKey
                busyKey: grid.busyKey
                installStage: grid.installStage
                installErrorKey: grid.installErrorKey
                reducedMotion: grid.reducedMotion
                showSource: grid.mixed || cell.modelData.category === "apps"
                onActivated: grid.activated(cell.modelData)
                onInstallRequested: grid.installRequested(cell.modelData)
            }
        }
    }

    Rectangle {
        anchors { right: parent.right; rightMargin: Tokens.s2 }
        width: 4
        radius: 2
        color: Tokens.line
        visible: view.contentHeight > view.height
        height: Math.max(32, view.height * view.visibleArea.heightRatio)
        y: (view.height - height) * Math.min(1, view.contentY / Math.max(1, view.contentHeight - view.height))
    }
}
