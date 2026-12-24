import QtQuick
import qs.Ui.Singletons
import "lib/store.js" as StoreLogic

// The landing page: the picks on top, then one row of tiles per shelf. A row
// shows what fits; its heading opens the page that has the rest.
FocusScope {
    id: home

    property var slides: []
    property var tiles: []
    property var shelves: []            // [{ title, route, items }]
    property string busyKey: ""
    property string installStage: ""
    property string installErrorKey: ""
    property bool reducedMotion: false
    property bool keyboardNav: false
    property int atRow: 0
    property int atCol: 0

    signal installRequested(var item)
    signal detailsRequested(var item)
    signal routeRequested(string route)

    readonly property int columns: Math.max(2, Math.floor((page.width + Tokens.s3) / 168))
    readonly property real tileW: Math.floor((page.width - Tokens.s3 * (columns - 1)) / columns)

    activeFocusOnTab: true

    function shown(row) {
        const shelf = shelves[row];
        return shelf ? Math.min(shelf.items.length, columns) : 0;
    }
    function move(dRow, dCol) {
        if (shelves.length === 0)
            return;
        if (keyboardNav) {
            atRow = Math.max(0, Math.min(shelves.length - 1, atRow + dRow));
            atCol += dCol;
        }
        keyboardNav = true;
        atCol = Math.max(0, Math.min(shown(atRow) - 1, atCol));
        const row = rows.itemAt(atRow);
        if (!row)
            return;
        // Back at the first row, the picks come into view again.
        const top = atRow === 0 ? 0 : page.y + row.y - Tokens.s4;
        const bottom = page.y + row.y + row.height + Tokens.s4;
        const y = top < view.contentY ? top : Math.max(view.contentY, bottom - view.height);
        view.contentY = Math.max(0, Math.min(Math.max(0, view.contentHeight - view.height), y));
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Left) home.move(0, -1);
        else if (event.key === Qt.Key_Right) home.move(0, 1);
        else if (event.key === Qt.Key_Up) home.move(-1, 0);
        else if (event.key === Qt.Key_Down) home.move(1, 0);
        else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && home.keyboardNav
                && home.atCol < home.shown(home.atRow))
            home.detailsRequested(home.shelves[home.atRow].items[home.atCol]);
        else return;
        event.accepted = true;
    }

    Flickable {
        id: view
        anchors.fill: parent
        contentHeight: page.height + Tokens.s5 * 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Behavior on contentY {
            enabled: !home.reducedMotion && !view.dragging && !view.flicking
            NumberAnimation { duration: Tokens.move; easing.type: Tokens.ease }
        }

        HoverHandler {
            property point last: Qt.point(-1, -1)
            onPointChanged: {
                const at = point.scenePosition;
                if (at.x === last.x && at.y === last.y)
                    return;
                last = Qt.point(at.x, at.y);
                home.keyboardNav = false;
            }
        }

        Column {
            id: page
            x: Tokens.s5
            y: Tokens.s5
            width: view.width - Tokens.s5 * 2
            spacing: Tokens.s5

            ShowroomStage {
                objectName: "toren-store-stage"
                width: parent.width
                height: implicitHeight
                visible: home.slides.length > 0
                slides: home.slides
                tiles: home.tiles
                busyKey: home.busyKey
                installStage: home.installStage
                reducedMotion: home.reducedMotion
                onInstallRequested: item => home.installRequested(item)
                onDetailsRequested: item => home.detailsRequested(item)
            }

            Repeater {
                id: rows
                model: home.shelves.length
                delegate: Column {
                    id: shelf
                    required property int index
                    readonly property var entry: home.shelves[index] || ({ title: "", route: "", items: [] })
                    width: page.width
                    spacing: Tokens.s3

                    Item {
                        id: heading
                        readonly property bool links: shelf.entry.route !== ""
                        width: headingRow.width
                        height: 26
                        activeFocusOnTab: links
                        Accessible.role: links ? Accessible.Button : Accessible.Heading
                        Accessible.name: headingText.text
                        Accessible.onPressAction: if (links) home.routeRequested(shelf.entry.route)
                        Keys.onReturnPressed: if (links) home.routeRequested(shelf.entry.route)
                        Row {
                            id: headingRow
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s1
                            Text {
                                id: headingText
                                text: I18n.tr(shelf.entry.title)
                                color: Tokens.ink
                                font.family: Tokens.display
                                font.pixelSize: 19
                                font.weight: Font.DemiBold
                                font.underline: heading.activeFocus
                            }
                            Text {
                                visible: heading.links
                                anchors.verticalCenter: headingText.verticalCenter
                                text: "chevron_right"
                                color: headingHover.hovered ? Tokens.sun : Tokens.inkDim
                                font.family: "Material Symbols Rounded"
                                font.pixelSize: 22
                            }
                        }
                        HoverHandler { id: headingHover; enabled: heading.links; cursorShape: Qt.PointingHandCursor }
                        TapHandler { enabled: heading.links; onTapped: home.routeRequested(shelf.entry.route) }
                    }

                    Row {
                        spacing: Tokens.s3
                        Repeater {
                            model: home.shown(shelf.index)
                            delegate: ProductCard {
                                required property int index
                                width: home.tileW
                                height: 214
                                layout: "tile"
                                item: shelf.entry.items[index] || null
                                focusVisible: home.activeFocus && home.keyboardNav
                                        && home.atRow === shelf.index && home.atCol === index
                                busyKey: home.busyKey
                                installStage: home.installStage
                                installErrorKey: home.installErrorKey
                                reducedMotion: home.reducedMotion
                                onActivated: home.detailsRequested(item)
                                onInstallRequested: home.installRequested(item)
                            }
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        anchors { right: parent.right; rightMargin: Tokens.s1 }
        width: 4
        radius: 2
        color: Tokens.line
        visible: view.contentHeight > view.height
        height: Math.max(32, view.height * view.visibleArea.heightRatio)
        y: (view.height - height) * Math.min(1, view.contentY / Math.max(1, view.contentHeight - view.height))
    }
}
