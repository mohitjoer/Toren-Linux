pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

ColumnLayout {
    id: root
    spacing: 8

    signal closeRequested()

    property string filter: "all"
    property bool confirmingClear: false
    readonly property int pinnedCount: ClipboardHistory.entries.filter(e => e.starred).length
    readonly property int clearable: ClipboardHistory.entries.length - root.pinnedCount

    readonly property var filters: [
        { key: "all", icon: "content_paste", name: Translation.tr("All") },
        { key: "text", icon: "notes", name: Translation.tr("Text") },
        { key: "image", icon: "image", name: Translation.tr("Images") },
        { key: "pinned", icon: "keep", name: Translation.tr("Pinned") }
    ]

    readonly property var shown: {
        const query = search.text.trim().toLowerCase();
        return ClipboardHistory.entries.filter(e => {
            if (root.filter === "pinned" ? !e.starred : (root.filter !== "all" && root.kindOf(e) !== root.filter))
                return false;
            return query === "" || `${e.preview ?? ""} ${e.mime}`.toLowerCase().includes(query);
        });
    }

    function kindOf(entry: var): string {
        return entry.mime.startsWith("image/") ? "image" : entry.kind;
    }
    function paste(entry: var): void {
        if (!entry)
            return;
        root.closeRequested();
        ClipboardHistory.paste(entry.id);
    }
    function copy(entry: var): void {
        if (!entry)
            return;
        ClipboardHistory.copy(entry.id);
        root.closeRequested();
    }
    function togglePin(entry: var): void {
        if (entry)
            ClipboardHistory.pin(entry.id, !entry.starred);
    }
    function remove(entry: var): void {
        if (entry)
            ClipboardHistory.remove(entry.id);
    }
    function cycleFilter(step: int): void {
        const at = root.filters.findIndex(f => f.key === root.filter);
        root.filter = root.filters[(at + step + root.filters.length) % root.filters.length].key;
    }

    // Later, once the list holds the new rows: removing rows moves the selection.
    onFilterChanged: Qt.callLater(root.selectFirst)
    function selectFirst(): void {
        list.currentIndex = 0;
        list.positionViewAtBeginning();
    }

    component HeaderButton: RippleButton {
        id: headerButton
        property color colText: Appearance.colors.colOnLayer1
        implicitHeight: 28
        implicitWidth: label.implicitWidth + 24
        buttonRadius: Appearance.rounding.full
        colBackground: Appearance.colors.colLayer1
        contentItem: StyledText {
            id: label
            text: headerButton.buttonText
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: headerButton.colText
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    component IconButton: RippleButton {
        id: iconButton
        property string symbol
        property string tip
        property bool filled: false
        implicitWidth: 26
        implicitHeight: 26
        buttonRadius: Appearance.rounding.full
        contentItem: MaterialSymbol {
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: iconButton.symbol
            iconSize: Appearance.font.pixelSize.normal
            fill: iconButton.filled ? 1 : 0
            color: iconButton.filled ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
        }
        StyledToolTip {
            text: iconButton.tip
        }
    }

    // ── Title, clear, close ─────────────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 28
        spacing: 8

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: 6
            text: root.confirmingClear ? Translation.tr("Clear everything that isn't pinned?") : Translation.tr("Clipboard")
            font.pixelSize: root.confirmingClear ? Appearance.font.pixelSize.small : Appearance.font.pixelSize.normal
            color: Appearance.colors.colOnLayer0
            elide: Text.ElideRight
        }
        HeaderButton {
            visible: root.confirmingClear
            buttonText: Translation.tr("Clear")
            colBackground: Appearance.colors.colErrorContainer
            colBackgroundHover: Appearance.colors.colErrorContainerHover
            colText: Appearance.colors.colOnErrorContainer
            onClicked: {
                ClipboardHistory.clear();
                root.confirmingClear = false;
            }
        }
        HeaderButton {
            visible: root.confirmingClear
            buttonText: Translation.tr("Cancel")
            onClicked: root.confirmingClear = false
        }
        HeaderButton {
            visible: !root.confirmingClear && root.clearable > 0
            buttonText: Translation.tr("Clear all")
            onClicked: root.confirmingClear = true
        }
        IconButton {
            visible: !root.confirmingClear
            symbol: "close"
            tip: Translation.tr("Close")
            onClicked: root.closeRequested()
        }
    }

    // ── Search ──────────────────────────────────────────────────────────────
    ToolbarTextField {
        id: search
        Layout.fillWidth: true
        Layout.fillHeight: false
        Layout.preferredHeight: 34
        padding: 6
        leftPadding: 14
        focus: true
        placeholderText: Translation.tr("Search what you copied")
        onTextChanged: Qt.callLater(root.selectFirst)
        Component.onCompleted: forceActiveFocus()

        Keys.onPressed: event => {
            const entry = root.shown[list.currentIndex];
            const ctrl = event.modifiers & Qt.ControlModifier;
            event.accepted = true;
            if (event.key === Qt.Key_Escape) {
                if (root.confirmingClear)
                    root.confirmingClear = false;
                else
                    root.closeRequested();
            } else if (event.key === Qt.Key_Down) {
                list.incrementCurrentIndex();
            } else if (event.key === Qt.Key_Up) {
                list.decrementCurrentIndex();
            } else if (event.key === Qt.Key_Tab) {
                root.cycleFilter(1);
            } else if (event.key === Qt.Key_Backtab) {
                root.cycleFilter(-1);
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.paste(entry);
            } else if (ctrl && event.key === Qt.Key_C && search.selectedText === "") {
                root.copy(entry);
            } else if (ctrl && event.key === Qt.Key_P) {
                root.togglePin(entry);
            } else if (event.key === Qt.Key_Delete && search.cursorPosition === search.length) {
                root.remove(entry);
            } else {
                event.accepted = false;
            }
        }
    }

    // ── All, text, images, pinned ───────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        spacing: 4

        Repeater {
            model: root.filters
            delegate: RippleButton {
                id: chip
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 28
                buttonRadius: Appearance.rounding.full
                toggled: root.filter === modelData.key
                colBackground: Appearance.colors.colLayer1
                colBackgroundToggled: Appearance.colors.colSecondaryContainer
                colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                onClicked: root.filter = modelData.key

                contentItem: Item {
                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol {
                            text: chip.modelData.icon
                            iconSize: Appearance.font.pixelSize.normal
                            fill: chip.toggled ? 1 : 0
                            color: chip.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            text: chip.modelData.name
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: chip.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                        }
                    }
                }
            }
        }
    }

    // ── The history ─────────────────────────────────────────────────────────
    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true

        ListView {
            id: list
            anchors.fill: parent
            clip: true
            spacing: 4
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: 0
            // Keyed by id, so pinning or deleting keeps the scroll position.
            model: ScriptModel {
                values: root.shown
                objectProp: "id"
            }
            onCountChanged: if (currentIndex < 0 && count > 0) currentIndex = 0

            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                readonly property var entry: ClipboardHistory.byId[modelData.id] ?? modelData
                readonly property bool isImage: root.kindOf(entry) === "image"
                readonly property bool hasThumb: (entry.thumb ?? "") !== ""
                readonly property bool isLink: /^https?:\/\/\S+$/.test((entry.preview ?? "").trim())
                readonly property bool current: ListView.isCurrentItem

                width: ListView.view.width
                height: Math.max(42, body.implicitHeight + 12)
                radius: Appearance.rounding.small
                color: hover.hovered || current ? Appearance.colors.colLayer1Hover : Appearance.colors.colLayer1
                border.width: current ? 1 : 0
                border.color: Appearance.colors.colPrimary

                HoverHandler {
                    id: hover
                    cursorShape: Qt.PointingHandCursor
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.paste(row.entry)
                }

                RowLayout {
                    id: body
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 10
                        rightMargin: 6
                    }
                    spacing: 8

                    MaterialSymbol {
                        visible: !row.hasThumb
                        text: row.isImage ? "image" : row.entry.kind === "binary" ? "draft" : row.isLink ? "link" : "notes"
                        iconSize: Appearance.font.pixelSize.larger
                        color: Appearance.colors.colSubtext
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        Image {
                            visible: row.hasThumb
                            Layout.fillWidth: true
                            Layout.preferredHeight: row.hasThumb ? Math.min(80, row.entry.thumbH ?? 80) : 0
                            source: row.hasThumb ? `file://${row.entry.thumb}` : ""
                            fillMode: Image.PreserveAspectFit
                            horizontalAlignment: Image.AlignLeft
                            asynchronous: true
                        }
                        StyledText {
                            visible: !row.hasThumb
                            Layout.fillWidth: true
                            text: row.entry.kind === "text" ? row.entry.preview.trim() : row.entry.mime
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: root.details(row.entry, row.isImage)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                            elide: Text.ElideRight
                        }
                    }

                    RowLayout {
                        spacing: 0
                        readonly property bool shown: hover.hovered || row.current
                        IconButton {
                            opacity: parent.shown ? 1 : 0
                            symbol: "content_copy"
                            tip: Translation.tr("Copy")
                            onClicked: root.copy(row.entry)
                        }
                        IconButton {
                            opacity: parent.shown || row.entry.starred ? 1 : 0
                            symbol: "keep"
                            filled: row.entry.starred
                            tip: row.entry.starred ? Translation.tr("Unpin") : Translation.tr("Pin")
                            onClicked: root.togglePin(row.entry)
                        }
                        IconButton {
                            opacity: parent.shown ? 1 : 0
                            symbol: "delete"
                            tip: Translation.tr("Delete")
                            onClicked: root.remove(row.entry)
                        }
                    }
                }
            }
        }

        PagePlaceholder {
            shown: root.shown.length === 0
            icon: root.filter === "image" ? "image" : root.filter === "pinned" ? "keep" : "content_paste"
            title: !ClipboardHistory.connected ? Translation.tr("The clipboard service isn't running")
                : search.text !== "" ? Translation.tr("No matches")
                : root.filter === "pinned" ? Translation.tr("Nothing pinned yet")
                : Translation.tr("Text and images you copy appear here")
        }
    }

    function details(entry: var, isImage: bool): string {
        const parts = [];
        if (isImage)
            parts.push(entry.mime.replace("image/", "").toUpperCase());
        const kb = entry.size / 1024;
        parts.push(kb >= 1024 ? `${(kb / 1024).toFixed(1)} MB` : kb >= 1 ? `${Math.round(kb)} KB` : `${entry.size} B`);
        if (entry.ts) {
            const date = new Date(entry.ts);
            const today = date.toDateString() === new Date().toDateString();
            parts.push(Qt.formatDateTime(date, today ? "hh:mm" : "d MMM, hh:mm"));
        }
        return parts.join("  ·  ");
    }
}
