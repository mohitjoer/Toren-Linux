pragma ComponentBehavior: Bound

import Qt.labs.synchronizer
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Item { // Wrapper
    id: root

    readonly property string xdgConfigHome: Directories.config
    readonly property int typingDebounceInterval: 200
    readonly property int typingResultLimit: 15 // Should be enough to cover the whole view

    property string searchingText: LauncherSearch.query
    property bool showResults: searchingText != "" || ((LauncherSearch.results?.length ?? 0) > 0)
    readonly property real launcherWidth: 880
    // Its opening animation is over: only then does a change of height move.
    property bool settled: true
    readonly property int gridColumns: 8
    readonly property real tileWidth: 102
    readonly property real tileHeight: 90
    property int gridSelectedIndex: 0

    // The rows of the list below. The list only gets them while it shows: each
    // row costs megabytes, and apps are shown in the grid instead.
    property var listResults: []

    readonly property bool isAppGridMode: {
        if (searchBar.searchPrefixType !== SearchBar.SearchPrefixType.DefaultSearch
            && searchBar.searchPrefixType !== SearchBar.SearchPrefixType.App)
            return false;
        const res = LauncherSearch.results ?? [];
        if (root.searchingText === "") return true;
        return res.length === 0 || res.every(r => r && r.type === Translation.tr("App"));
    }

    readonly property var gridApps: {
        const res = LauncherSearch.results ?? [];
        return res.filter(r => r && r.type === Translation.tr("App"));
    }

    readonly property var pinnedGridApps: {
        if (root.searchingText !== "") return [];
        const pins = (Config.options?.dock?.pinnedApps ?? []).map(p => String(p).toLowerCase());
        if (pins.length === 0) return [];
        const out = [];
        for (const p of pins) {
            const match = root.gridApps.find(a => {
                const idL = (a.id ?? "").toLowerCase();
                return idL === p || idL.includes(p) || p.includes(idL);
            });
            if (match && out.indexOf(match) < 0) out.push(match);
        }
        return out;
    }

    readonly property var combinedGridApps: pinnedGridApps.concat(gridApps)

    function isAppPinned(entry) {
        if (!entry?.id) return false;
        const idL = String(entry.id).toLowerCase();
        const pins = Config.options?.dock?.pinnedApps ?? [];
        return pins.some(p => {
            const pL = String(p).toLowerCase();
            return idL === pL || idL.includes(pL) || pL.includes(idL);
        });
    }

    function launchGridIndex(idx) {
        const list = root.combinedGridApps;
        if (idx >= 0 && idx < list.length && list[idx]) {
            GlobalStates.overviewOpen = false;
            list[idx].execute();
        }
    }

    function moveGridSelection(delta) {
        const len = root.combinedGridApps.length;
        if (len === 0) return;
        let next = root.gridSelectedIndex + delta;
        if (next < 0) next = 0;
        if (next >= len) next = len - 1;
        root.gridSelectedIndex = next;
    }

    onCombinedGridAppsChanged: {
        if (gridSelectedIndex >= combinedGridApps.length)
            gridSelectedIndex = 0;
    }
    implicitWidth: launcherWidth + Appearance.sizes.elevationMargin * 2
    implicitHeight: searchWidgetContent.implicitHeight + Appearance.sizes.elevationMargin * 2

    Component.onCompleted: {
        root.listResults = LauncherSearch.results ?? [];
    }

    function focusFirstItem() {
        appResults.currentIndex = 0;
        root.gridSelectedIndex = 0;
    }

    function focusSearchInput() {
        searchBar.forceFocus();
    }

    function disableExpandAnimation() {
        searchBar.animateWidth = false;
    }

    function cancelSearch() {
        searchBar.searchInput.selectAll();
        LauncherSearch.query = "";
        searchBar.animateWidth = true;
        root.listResults = LauncherSearch.results ?? [];
        appResults.currentIndex = 0;
        appResults.contentY = 0;
        appResults.positionViewAtBeginning();
    }

    function setSearchingText(text) {
        searchBar.searchInput.text = text;
        LauncherSearch.query = text;
    }

    Keys.onPressed: event => {
        // Prevent Esc and Backspace from registering
        if (event.key === Qt.Key_Escape)
            return;

        // Handle Backspace: focus and delete character if not focused
        if (event.key === Qt.Key_Backspace) {
            if (!searchBar.searchInput.activeFocus) {
                root.focusSearchInput();
                if (event.modifiers & Qt.ControlModifier) {
                    // Delete word before cursor
                    let text = searchBar.searchInput.text;
                    let pos = searchBar.searchInput.cursorPosition;
                    if (pos > 0) {
                        // Find the start of the previous word
                        let left = text.slice(0, pos);
                        let match = left.match(/(\s*\S+)\s*$/);
                        let deleteLen = match ? match[0].length : 1;
                        searchBar.searchInput.text = text.slice(0, pos - deleteLen) + text.slice(pos);
                        searchBar.searchInput.cursorPosition = pos - deleteLen;
                    }
                } else {
                    // Delete character before cursor if any
                    if (searchBar.searchInput.cursorPosition > 0) {
                        searchBar.searchInput.text = searchBar.searchInput.text.slice(0, searchBar.searchInput.cursorPosition - 1) + searchBar.searchInput.text.slice(searchBar.searchInput.cursorPosition);
                        searchBar.searchInput.cursorPosition -= 1;
                    }
                }
                // Always move cursor to end after programmatic edit
                searchBar.searchInput.cursorPosition = searchBar.searchInput.text.length;
                event.accepted = true;
            }
            // If already focused, let TextField handle it
            return;
        }

        // Only handle visible printable characters (ignore control chars, arrows, etc.)
        if (event.text && event.text.length === 1 && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Return && event.key !== Qt.Key_Delete && event.text.charCodeAt(0) >= 0x20)
        {
            if (!searchBar.searchInput.activeFocus) {
                root.focusSearchInput();
                // Insert the character at the cursor position
                searchBar.searchInput.text = searchBar.searchInput.text.slice(0, searchBar.searchInput.cursorPosition) + event.text + searchBar.searchInput.text.slice(searchBar.searchInput.cursorPosition);
                searchBar.searchInput.cursorPosition += 1;
                event.accepted = true;
                root.focusFirstItem();
            }
        }
    }

    StyledRectangularShadow {
        target: searchWidgetContent
    }

    Rectangle { // Background
        id: searchWidgetContent
        anchors {
            top: parent.top
            horizontalCenter: parent.horizontalCenter
            topMargin: Appearance.sizes.elevationMargin
        }
        clip: true
        implicitWidth: root.launcherWidth
        implicitHeight: columnLayout.implicitHeight
        radius: Appearance.corner(4)
        color: Appearance.colors.colLayer0
        border.width: 1
        border.color: Appearance.colors.colLayer0Border

        Behavior on implicitHeight {
            id: searchHeightBehavior
            enabled: GlobalStates.overviewOpen && root.showResults && root.settled
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        ColumnLayout {
            id: columnLayout
            width: root.launcherWidth
            spacing: 0

            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: searchWidgetContent.width
                    height: searchWidgetContent.height
                    radius: searchWidgetContent.radius
                }
            }

            SearchBar {
                id: searchBar
                Layout.fillWidth: true
                Synchronizer on searchingText {
                    property alias source: root.searchingText
                }

                onAccepted: {
                    if (root.isAppGridMode) {
                        root.launchGridIndex(root.gridSelectedIndex);
                        return;
                    }
                    if (appResults.count > 0) {
                        let firstItem = appResults.itemAtIndex(0);
                        if (firstItem && firstItem.clicked) {
                            firstItem.clicked();
                        }
                    }
                }

                onNavigateDown: {
                    if (root.isAppGridMode) {
                        root.moveGridSelection(root.gridColumns);
                        return;
                    }
                    if (appResults.count > 0) {
                        appResults.forceActiveFocus();
                        // The first one is chosen already, while typing
                        appResults.currentIndex = Math.min(1, appResults.count - 1);
                    }
                }

                onNavigateUp: {
                    if (root.isAppGridMode)
                        root.moveGridSelection(-root.gridColumns);
                }

                onNavigateLeft: {
                    if (root.isAppGridMode)
                        root.moveGridSelection(-1);
                }

                onNavigateRight: {
                    if (root.isAppGridMode)
                        root.moveGridSelection(1);
                }
            }

            Rectangle {
                // Separator
                visible: root.showResults
                Layout.fillWidth: true
                height: 1
                color: Appearance.colors.colLayer0Border
            }

            Flickable {
                id: gridScroll
                visible: root.showResults && root.isAppGridMode
                Layout.fillWidth: true
                implicitHeight: Math.min(520, gridCol.implicitHeight + 24)
                contentHeight: gridCol.implicitHeight + 24
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ScrollBar.vertical: ScrollBar {
                    policy: gridScroll.contentHeight > gridScroll.height ? ScrollBar.AlwaysOn : ScrollBar.AsNeeded
                    width: 6
                    contentItem: Rectangle {
                        implicitWidth: 4
                        radius: 2
                        color: ColorUtils.transparentize(Appearance.colors.colSubtext, 0.55)
                    }
                }

                Column {
                    id: gridCol
                    x: 16
                    y: 12
                    width: root.launcherWidth - 32
                    spacing: 14

                    // PINNED section
                    Column {
                        visible: root.pinnedGridApps.length > 0
                        width: parent.width
                        spacing: 8

                        StyledText {
                            text: Translation.tr("PINNED") + "  " + root.pinnedGridApps.length
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.0
                            color: Appearance.colors.colSubtext
                        }

                        Grid {
                            columns: root.gridColumns
                            columnSpacing: 4
                            rowSpacing: 4

                            Repeater {
                                model: root.pinnedGridApps
                                delegate: Rectangle {
                                    id: pinnedTile
                                    required property var modelData
                                    required property int index
                                    readonly property bool selected: root.gridSelectedIndex === index || pinnedArea.containsMouse

                                    width: root.tileWidth
                                    height: root.tileHeight
                                    radius: 2
                                    color: root.gridSelectedIndex === index
                                        ? Appearance.colors.colLayer2
                                        : (pinnedArea.containsMouse ? Appearance.colors.colLayer1Hover : "transparent")
                                    border.width: root.gridSelectedIndex === index ? 1 : 0
                                    border.color: Appearance.colors.colOutlineVariant

                                    Column {
                                        anchors.centerIn: parent
                                        width: parent.width - 10
                                        spacing: 6

                                        IconImage {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            source: Quickshell.iconPath(pinnedTile.modelData.iconName, "application-x-executable")
                                            implicitSize: 40
                                        }

                                        StyledText {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideRight
                                            font.pixelSize: 11
                                            color: Appearance.colors.colOnLayer0
                                            text: pinnedTile.modelData.name || ""
                                        }
                                    }

                                    MouseArea {
                                        id: pinnedArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: Qt.PointingHandCursor
                                        onEntered: root.gridSelectedIndex = pinnedTile.index
                                        onClicked: (mouse) => {
                                            if (mouse.button === Qt.RightButton) {
                                                if (pinnedTile.modelData.id)
                                                    TaskbarApps.togglePin(pinnedTile.modelData.id);
                                                return;
                                            }
                                            GlobalStates.overviewOpen = false;
                                            pinnedTile.modelData.execute();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ALL APPS section
                    Column {
                        width: parent.width
                        spacing: 8

                        StyledText {
                            text: (root.searchingText === "" ? Translation.tr("ALL APPS") : Translation.tr("APPS")) + "  " + root.gridApps.length
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.0
                            color: Appearance.colors.colSubtext
                        }

                        Grid {
                            columns: root.gridColumns
                            columnSpacing: 4
                            rowSpacing: 4

                            Repeater {
                                model: root.gridApps
                                delegate: Rectangle {
                                    id: appTile
                                    required property var modelData
                                    required property int index
                                    readonly property int globalIdx: root.pinnedGridApps.length + index
                                    readonly property bool pinned: root.isAppPinned(modelData)

                                    width: root.tileWidth
                                    height: root.tileHeight
                                    radius: 2
                                    color: root.gridSelectedIndex === globalIdx
                                        ? Appearance.colors.colLayer2
                                        : (appArea.containsMouse ? Appearance.colors.colLayer1Hover : "transparent")
                                    border.width: root.gridSelectedIndex === globalIdx ? 1 : 0
                                    border.color: Appearance.colors.colOutlineVariant

                                    MaterialSymbol {
                                        visible: appTile.pinned
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.topMargin: 6
                                        anchors.rightMargin: 6
                                        iconSize: 11
                                        text: "keep"
                                        color: ColorUtils.transparentize(Appearance.colors.colSubtext, 0.35)
                                    }

                                    Column {
                                        anchors.centerIn: parent
                                        width: parent.width - 10
                                        spacing: 6

                                        IconImage {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            source: Quickshell.iconPath(appTile.modelData.iconName, "application-x-executable")
                                            implicitSize: 40
                                        }

                                        StyledText {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideRight
                                            font.pixelSize: 11
                                            color: Appearance.colors.colOnLayer0
                                            text: appTile.modelData.name || ""
                                        }
                                    }

                                    MouseArea {
                                        id: appArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: Qt.PointingHandCursor
                                        onEntered: root.gridSelectedIndex = appTile.globalIdx
                                        onClicked: (mouse) => {
                                            if (mouse.button === Qt.RightButton) {
                                                if (appTile.modelData.id)
                                                    TaskbarApps.togglePin(appTile.modelData.id);
                                                return;
                                            }
                                            GlobalStates.overviewOpen = false;
                                            appTile.modelData.execute();
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            ListView { // App results (special search prefixes: math, clipboard, emojis, etc.)
                id: appResults
                visible: root.showResults && !root.isAppGridMode
                Layout.fillWidth: true
                implicitHeight: Math.min(480, appResults.contentHeight + topMargin + bottomMargin)
                clip: true
                topMargin: 8
                bottomMargin: 8
                leftMargin: 6
                rightMargin: 6
                spacing: 2
                KeyNavigation.up: searchBar.searchInput
                highlightMoveDuration: 100

                ScrollBar.vertical: ScrollBar {
                    id: resultScrollBar
                    policy: appResults.contentHeight > appResults.height ? ScrollBar.AlwaysOn : ScrollBar.AsNeeded
                    width: 6
                    active: true
                    contentItem: Rectangle {
                        implicitWidth: 4
                        radius: 2
                        color: resultScrollBar.hovered
                            ? Appearance.colors.colPrimary
                            : ColorUtils.transparentize(Appearance.colors.colSubtext, 0.6)
                    }
                }

                onFocusChanged: {
                    if (focus)
                        appResults.currentIndex = 0;
                }

                Connections {
                    target: root
                    function onSearchingTextChanged() {
                        if (appResults.count > 0)
                            appResults.currentIndex = 0;
                    }
                }

                Timer {
                    id: debounceTimer
                    interval: root.typingDebounceInterval
                    onTriggered: {
                        root.listResults = LauncherSearch.results ?? [];
                    }
                }

                Connections {
                    target: LauncherSearch
                    function onResultsChanged() {
                        if (root.searchingText === "") {
                            root.listResults = LauncherSearch.results ?? [];
                            appResults.currentIndex = 0;
                            appResults.contentY = 0;
                            appResults.positionViewAtBeginning();
                        } else {
                            root.listResults = (LauncherSearch.results ?? []).slice(0, root.typingResultLimit);
                            debounceTimer.restart();
                        }
                        root.focusFirstItem();
                    }
                }

                model: ScriptModel {
                    id: resultModel
                    objectProp: "key"
                    values: root.visible && !root.isAppGridMode ? root.listResults : []
                }

                delegate: SearchItem {
                    id: searchItem
                    required property var modelData
                    anchors.left: parent?.left
                    anchors.right: parent?.right
                    entry: modelData
                    query: StringUtils.cleanOnePrefix(root.searchingText, [Config.options.search.prefix.action, Config.options.search.prefix.app, Config.options.search.prefix.clipboard, Config.options.search.prefix.emojis, Config.options.search.prefix.math, Config.options.search.prefix.shellCommand, Config.options.search.prefix.webSearch])

                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Tab) {
                            if (LauncherSearch.results.length === 0)
                                return;
                            const tabbedText = searchItem.modelData.name;
                            LauncherSearch.query = tabbedText;
                            searchBar.searchInput.text = tabbedText;
                            event.accepted = true;
                            root.focusSearchInput();
                        }
                    }
                }
            }

            Rectangle {
                // Bottom separator
                visible: root.showResults
                Layout.fillWidth: true
                height: 1
                color: Appearance.colors.colLayer0Border
            }

            RowLayout {
                visible: root.showResults
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                spacing: 12

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                    text: {
                        let cnt = root.isAppGridMode ? root.gridApps.length : appResults.count;
                        if (root.searchingText === "") {
                            return cnt + (cnt === 1 ? " application" : " applications");
                        }
                        return cnt + (cnt === 1 ? " result" : " results");
                    }
                }

                Item { Layout.fillWidth: true }

                RowLayout {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 12

                    RowLayout {
                        spacing: 4
                        Rectangle {
                            implicitWidth: 18
                            implicitHeight: 18
                            radius: Appearance.corner(4)
                            color: Appearance.colors.colLayer1
                            border.width: 1
                            border.color: Appearance.colors.colLayer0Border
                            MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 12
                                text: "keyboard_arrow_up"
                                color: Appearance.colors.colSubtext
                            }
                        }
                        Rectangle {
                            implicitWidth: 18
                            implicitHeight: 18
                            radius: Appearance.corner(4)
                            color: Appearance.colors.colLayer1
                            border.width: 1
                            border.color: Appearance.colors.colLayer0Border
                            MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 12
                                text: "keyboard_arrow_down"
                                color: Appearance.colors.colSubtext
                            }
                        }
                        StyledText {
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                            text: "Navigate"
                        }
                    }

                    RowLayout {
                        spacing: 4
                        Rectangle {
                            implicitWidth: 20
                            implicitHeight: 18
                            radius: Appearance.corner(4)
                            color: Appearance.colors.colLayer1
                            border.width: 1
                            border.color: Appearance.colors.colLayer0Border
                            MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 12
                                text: "keyboard_return"
                                color: Appearance.colors.colSubtext
                            }
                        }
                        StyledText {
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                            text: "Open"
                        }
                    }

                    RowLayout {
                        spacing: 4
                        Rectangle {
                            implicitWidth: 28
                            implicitHeight: 18
                            radius: Appearance.corner(4)
                            color: Appearance.colors.colLayer1
                            border.width: 1
                            border.color: Appearance.colors.colLayer0Border
                            StyledText {
                                anchors.centerIn: parent
                                font.pixelSize: 9
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colSubtext
                                text: "ESC"
                            }
                        }
                        StyledText {
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                            text: "Close"
                        }
                    }
                }
            }
        }
    }
}
