import QtQuick
import qs.Ui
import qs.Ui.Singletons
import "lib/store.js" as StoreLogic

FocusScope {
    id: detail

    property var item: null
    property bool open: false
    property rect originRect: Qt.rect(0, 0, 0, 0)
    property string busyKey: ""
    property string installStage: ""
    property string installErrorKey: ""
    property string installError: ""
    property bool reducedMotion: false
    // off by default: a product is shown as its author made it, and the dither is
    // a look you ask for (and the variant the install then fetches)
    property bool ditherOn: false
    readonly property bool hasDither: String(actionItem.artRaw || "") !== ""
    property real transitionProgress: open ? 1 : 0
    property int lightboxIndex: -1
    readonly property bool lightboxOpen: lightboxIndex >= 0 && lightboxIndex < galleryCount
    onOpenChanged: if (!open) lightboxIndex = -1

    function focusInitialAction() {
        closeButton.forceActiveFocus(Qt.OtherFocusReason);
    }

    signal closeRequested()
    signal installRequested(var item, bool dither, var components)
    signal retryRequested(var item, bool dither, var components)
    signal settingsRequested(var item)
    signal removeRequested(var item)
    signal cancelRequested()

    readonly property var actionItem: item || ({})
    readonly property string actionKey: StoreLogic.itemKey(actionItem)
    readonly property var screenshots: Array.isArray(actionItem.screenshots) ? actionItem.screenshots : []
    readonly property int screenshotCount: screenshots.length
    // The gallery and lightbox present whatever previews the product ships:
    // its screenshots, or — for a product that ships only cover art, like most
    // bar styles — that single image, so the preview is still expandable.
    readonly property var galleryShots: screenshotCount > 0
            ? screenshots
            : (String(actionItem.art || "") !== ""
                ? [String(hasDither && !ditherOn ? actionItem.artRaw : actionItem.art)] : [])
    readonly property int galleryCount: galleryShots.length
    property int galleryIndex: 0
    readonly property var tags: Array.isArray(actionItem.tags) ? actionItem.tags : []
    readonly property color accentColor: actionItem.accent ? Qt.color(actionItem.accent) : Tokens.sun
    readonly property string errorText: installErrorKey === actionKey ? installError : ""
    // What is known about the product, as label and value; empty ones are left out.
    readonly property var facts: [
        { label: I18n.tr("Version"), value: String(actionItem.version || actionItem.installedVersion || "") },
        { label: I18n.tr("Installed version"), value: actionItem.version && actionItem.installedVersion !== actionItem.version
                ? String(actionItem.installedVersion || "") : "" },
        { label: I18n.tr("Released"), value: releasedText },
        { label: I18n.tr("Source"), value: String(actionItem.category || "") === "apps" ? I18n.tr(StoreLogic.sourceLabel(actionItem)) : "" },
        // Names only: an author field often carries a mail address too.
        { label: I18n.tr("Publisher"), value: actionItem.verified === true ? I18n.tr("Verified on Flathub") : "" },
        { label: I18n.tr("Author"), value: String(actionItem.author || "").replace(/\s*<[^>]*>/g, "") },
        { label: I18n.tr("License"), value: String(actionItem.license || "") },
        { label: I18n.tr("Download size"), value: String(actionItem.downloadSize || "") },
        { label: String(actionItem.category || "") === "apps" ? I18n.tr("Space on disk") : I18n.tr("Size"), value: String(actionItem.size || "") },
        { label: I18n.tr("Works with"), value: valueText(actionItem.compatibility) },
        { label: I18n.tr("Contains"), value: valueText(actionItem.contents) }
    ].filter(fact => fact.value !== "")
    readonly property string releasedText: {
        const day = String(actionItem.released || "").split("-").map(Number);
        return day.length === 3 ? new Date(day[0], day[1] - 1, day[2]).toLocaleDateString(Qt.locale(), Locale.LongFormat) : "";
    }
    readonly property var moreLinks: Array.isArray(actionItem.links) ? actionItem.links : []
    readonly property bool isBundle: String(actionItem.category || "") === "bundles"
    // A plugins-category item the registry did not mark official: the store shows
    // it, but Toren neither reviews nor maintains it. Drives the warning + tag.
    readonly property bool isCommunityPlugin: String(actionItem.category || "") === "plugins"
            && !(actionItem.metadata && actionItem.metadata.verified === true)
            && !!(actionItem.metadata && actionItem.metadata.community === true)
    readonly property var components: (actionItem.metadata && Array.isArray(actionItem.metadata.items)) ? actionItem.metadata.items : []
    readonly property var coreComponents: components.filter(c => String(c.tier || "core") !== "optional")
    readonly property var optionalComponents: components.filter(c => String(c.tier || "core") === "optional")
    // Bundle items may carry a `group` label. Fold a tier's items into ordered
    // sections by that label (first appearance wins) so a long bundle reads as
    // labelled blocks instead of one wall. Items with no group collapse into a
    // single unlabelled section, which is what an ungrouped bundle still gets.
    // A plain object keyed by label would inherit Object.prototype, so a group
    // named "constructor" or "toString" would silently merge into the wrong
    // section. A bundle has a handful of sections, so scan them.
    function groupSections(list) {
        var out = [];
        for (var i = 0; i < list.length; i++) {
            var label = String(list[i].group || "");
            var section = null;
            for (var j = 0; j < out.length; j++) {
                if (out[j].label === label) {
                    section = out[j];
                    break;
                }
            }
            if (section === null) {
                section = { label: label, items: [] };
                out.push(section);
            }
            section.items.push(list[i]);
        }
        return out;
    }
    readonly property var coreGroups: groupSections(coreComponents)
    readonly property var optionalGroups: groupSections(optionalComponents)
    property var sel: ({})
    property var lastComponents: null
    readonly property var selectedNames: components.filter(c => sel[String(c.name)] === true).map(c => String(c.name))
    readonly property var allNames: components.map(c => String(c.name))
    onItemChanged: rebuildSelection()
    // Not with the item: the same page is filled in twice while it is open.
    onActionKeyChanged: galleryIndex = 0
    // The panel that names the product and holds its buttons, under Back.
    readonly property int panelW: Math.round(Math.min(300, width * 0.32))
    readonly property real topInset: Tokens.s4 + 34 + Tokens.s4
    readonly property real targetWidth: 128
    readonly property real targetHeight: 128
    readonly property real targetX: Tokens.s5 + (panelW - targetWidth) / 2
    readonly property real targetY: topInset + Tokens.s5
    readonly property rect effectiveOrigin: originRect.width > 0 && originRect.height > 0
            ? originRect
            : Qt.rect(targetX, targetY, targetWidth, targetHeight)

    visible: open || transitionProgress > 0
    focus: open
    clip: true

    function valueText(value) {
        return Array.isArray(value) ? value.join(", ") : String(value || "");
    }

    function mix(from, to) {
        return from + (to - from) * transitionProgress;
    }

    function triggerClose() {
        closeRequested();
    }

    function triggerInstall() {
        if (item && busyKey === "" && StoreLogic.primaryAction(actionItem) !== "INSTALLED"
                && !StoreLogic.isDownloadPaused(actionItem) && !StoreLogic.isUnavailable(actionItem)) {
            lastComponents = null;
            installRequested(actionItem, ditherOn, null);
        }
    }

    function triggerInstallAll() {
        if (item && busyKey === "" && !StoreLogic.isDownloadPaused(actionItem)
                && !StoreLogic.isUnavailable(actionItem)) {
            lastComponents = allNames;
            installRequested(actionItem, false, allNames);
        }
    }

    function triggerInstallSelected() {
        if (item && busyKey === "" && selectedNames.length > 0 && !StoreLogic.isDownloadPaused(actionItem)
                && !StoreLogic.isUnavailable(actionItem)) {
            lastComponents = selectedNames;
            installRequested(actionItem, false, selectedNames);
        }
    }

    function triggerRetry() {
        if (item && busyKey === "" && errorText !== "" && !StoreLogic.isDownloadPaused(actionItem)
                && !StoreLogic.isUnavailable(actionItem))
            retryRequested(actionItem, ditherOn, lastComponents);
    }

    function rebuildSelection() {
        var it = item || {};
        var comps = (it.metadata && Array.isArray(it.metadata.items)) ? it.metadata.items : [];
        var next = {};
        for (var i = 0; i < comps.length; i++) {
            var c = comps[i];
            next[String(c.name)] = (c.installed === true) || (String(c.tier || "core") !== "optional");
        }
        sel = next;
    }

    function toggleSel(name) {
        var next = {};
        for (var k in sel)
            next[k] = sel[k];
        next[name] = !next[name];
        sel = next;
    }

    function triggerSettings() {
        if (item && StoreLogic.secondaryAction(actionItem) !== "")
            settingsRequested(actionItem);
    }

    function triggerRemove() {
        if (item && busyKey === "" && StoreLogic.isInstalled(actionItem))
            removeRequested(actionItem);
    }

    function openLightbox(i) {
        if (i >= 0 && i < galleryCount)
            lightboxIndex = i;
    }
    function closeLightbox() {
        lightboxIndex = -1;
    }
    function stepLightbox(delta) {
        if (galleryCount > 0)
            lightboxIndex = (lightboxIndex + delta + galleryCount) % galleryCount;
    }

    Behavior on transitionProgress {
        enabled: !detail.reducedMotion
        NumberAnimation { duration: Tokens.swap; easing.type: Tokens.ease }
    }

    // A link out of the store: where it goes, in a hairline chip that opens the
    // URL in the user's browser. Hidden when the product names no such link.
    component LinkChip: Rectangle {
        property string text: ""
        property string url: ""
        property string label: ""
        implicitWidth: linkText.implicitWidth + Tokens.s3 * 2
        implicitHeight: 28
        radius: Tokens.radius
        color: activeFocus || linkHover.hovered ? Tokens.tint10 : "transparent"
        border.width: Tokens.border
        border.color: activeFocus ? Tokens.bone : (linkHover.hovered ? Tokens.lineStrong : Tokens.line)
        activeFocusOnTab: visible
        Behavior on color { ColorAnimation { duration: Tokens.snap } }
        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: openLink()
        function openLink() { if (url !== "") Qt.openUrlExternally(url); }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                openLink();
                event.accepted = true;
            }
        }
        Text {
            anchors.centerIn: parent
            id: linkText
            text: parent.text + "  ↗"
            textFormat: Text.PlainText
            color: Tokens.ink
            font.family: Tokens.ui
            font.pixelSize: Tokens.fMicro
        }
        HoverHandler { id: linkHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: openLink() }
    }

    // Modal input sink: swallow every pointer event that misses an interactive
    // child so the browse grid behind the open page never reacts to a click,
    // hover, or scroll. Declared first so the page stays on top.
    MouseArea {
        anchors.fill: parent
        enabled: detail.open
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => mouse.accepted = true
        onWheel: wheel => wheel.accepted = true
    }

    Rectangle {
        anchors.fill: parent
        color: Tokens.paperLift
        topLeftRadius: Tokens.radiusCard
        opacity: detail.transitionProgress
    }

    // One titled block of the right-hand side.
    component Section: Rectangle {
        id: section
        property string title: ""
        default property alias content: inner.data
        width: parent ? parent.width : 0
        implicitHeight: inner.implicitHeight + Tokens.s4 * 2
        height: implicitHeight
        radius: Tokens.radiusCard
        color: Tokens.tint5
        border.width: Tokens.border
        border.color: Tokens.lineSoft
        Column {
            id: inner
            x: Tokens.s4
            y: Tokens.s4
            width: parent.width - Tokens.s4 * 2
            spacing: Tokens.s3
            Text {
                text: section.title
                color: Tokens.ink
                font.family: Tokens.display
                font.pixelSize: 16
                font.weight: Font.DemiBold
            }
        }
    }
    component Prose: Text {
        width: parent ? parent.width : 0
        color: Tokens.inkDim
        font.family: Tokens.ui
        font.pixelSize: Tokens.fBody
        lineHeight: 1.25
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
    }

    Btn {
        id: closeButton
        objectName: "toren-store-detail-close"
        x: Tokens.s5
        y: Tokens.s4
        opacity: detail.transitionProgress
        focus: detail.open
        text: "←  " + I18n.tr("Back")
        Accessible.role: Accessible.Button
        Accessible.name: I18n.tr("Back")
        onAct: detail.triggerClose()
        Accessible.onPressAction: detail.triggerClose()
    }

    // LEFT: what it is and what can be done with it. Stays put while the right
    // side scrolls, so Install is always in reach.
    Rectangle {
        id: panel
        objectName: "toren-store-detail-dossier"
        x: Tokens.s5
        y: detail.topInset
        width: detail.panelW
        height: panelColumn.y + panelColumn.implicitHeight + Tokens.s5
        radius: Tokens.radiusCard
        color: Tokens.tint5
        border.width: Tokens.border
        border.color: Tokens.lineSoft
        opacity: detail.transitionProgress

        Column {
            id: panelColumn
            x: Tokens.s4
            y: Tokens.s5 + detail.targetHeight + Tokens.s4
            width: parent.width - Tokens.s4 * 2
            spacing: Tokens.s2

            Text {
                objectName: "toren-store-detail-title"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: StoreLogic.displayName(detail.actionItem)
                textFormat: Text.PlainText
                color: Tokens.ink
                font.family: Tokens.display
                font.pixelSize: Tokens.fTitle
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                // Names only: an author field often carries a mail address too.
                text: String(detail.actionItem.author || "").replace(/\s*<[^>]*>/g, "")
                        || I18n.tr(StoreLogic.sourceLabel(detail.actionItem))
                textFormat: Text.PlainText
                color: Tokens.sun
                font.family: Tokens.ui
                font.pixelSize: Tokens.fSmall
                elide: Text.ElideRight
            }
            Text {
                objectName: "toren-store-detail-status"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: [detail.isCommunityPlugin ? I18n.tr("Community") : ""]
                        .concat(StoreLogic.statusLabels(detail.actionItem).filter(label => label !== "AVAILABLE")
                                .map(label => Tokens.sentence(I18n.tr(label)))).filter(Boolean).join("  ·  ")
                visible: text !== ""
                color: Tokens.inkDim
                font.family: Tokens.ui
                font.pixelSize: Tokens.fSmall
                wrapMode: Text.Wrap
            }
            Text {
                objectName: "toren-store-detail-selected"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                visible: detail.isBundle && detail.components.length > 0
                text: I18n.tr("%1 of %2 selected").arg(detail.selectedNames.length).arg(detail.components.length)
                color: Tokens.inkDim
                font.family: Tokens.ui
                font.pixelSize: Tokens.fSmall
            }

            Item { width: 1; height: Tokens.s1 }

            Column {
                width: parent.width
                spacing: Tokens.s2

                Btn {
                    width: parent.width
                    implicitHeight: 40
                    objectName: "toren-store-detail-install-selected"
                    visible: detail.isBundle
                    text: detail.busyKey === detail.actionKey && detail.installStage !== ""
                            ? I18n.tr(detail.installStage)
                            : I18n.tr("INSTALL SELECTED")
                    primary: true
                    armed: detail.item !== null && detail.busyKey === "" && detail.selectedNames.length > 0
                            && !StoreLogic.isDownloadPaused(detail.actionItem) && !StoreLogic.isUnavailable(detail.actionItem)
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    onAct: detail.triggerInstallSelected()
                    Accessible.onPressAction: detail.triggerInstallSelected()
                }
                Btn {
                    width: parent.width
                    objectName: "toren-store-detail-install-all"
                    visible: detail.isBundle
                    text: I18n.tr("INSTALL ALL")
                    armed: detail.item !== null && detail.busyKey === ""
                            && !StoreLogic.isDownloadPaused(detail.actionItem) && !StoreLogic.isUnavailable(detail.actionItem)
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    onAct: detail.triggerInstallAll()
                    Accessible.onPressAction: detail.triggerInstallAll()
                }
                Btn {
                    width: parent.width
                    implicitHeight: 40
                    objectName: "toren-store-detail-install"
                    // Installed reads once, in the status line above; a greyed-out
                    // INSTALLED button beside it said the same thing again.
                    visible: !detail.isBundle && StoreLogic.primaryAction(detail.actionItem) !== "INSTALLED"
                            && detail.errorText === ""
                    text: detail.busyKey === detail.actionKey && detail.installStage !== ""
                            ? I18n.tr(detail.installStage)
                            : (StoreLogic.competingActionLabel(detail.busyKey, detail.actionKey, detail.installStage) !== ""
                                ? I18n.tr(StoreLogic.competingActionLabel(detail.busyKey, detail.actionKey, detail.installStage))
                                : I18n.tr(StoreLogic.primaryAction(detail.actionItem)))
                    primary: true
                    armed: detail.item !== null && detail.busyKey === ""
                            && StoreLogic.primaryAction(detail.actionItem) !== "INSTALLED"
                            && !StoreLogic.isDownloadPaused(detail.actionItem)
                            && !StoreLogic.isUnavailable(detail.actionItem)
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    onAct: detail.triggerInstall()
                    Accessible.onPressAction: detail.triggerInstall()
                }
                Btn {
                    width: parent.width
                    implicitHeight: 40
                    objectName: "toren-store-detail-retry"
                    primary: true
                    text: I18n.tr("RETRY")
                    visible: detail.errorText !== ""
                    armed: visible && detail.busyKey === ""
                            && !StoreLogic.isDownloadPaused(detail.actionItem) && !StoreLogic.isUnavailable(detail.actionItem)
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    onAct: detail.triggerRetry()
                    Accessible.onPressAction: detail.triggerRetry()
                }
                Btn {
                    width: parent.width
                    objectName: "toren-store-detail-cancel"
                    text: I18n.tr("CANCEL")
                    visible: detail.busyKey !== "" && detail.busyKey === detail.actionKey
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    onAct: detail.cancelRequested()
                    Accessible.onPressAction: detail.cancelRequested()
                }
                Btn {
                    width: parent.width
                    objectName: "toren-store-detail-settings"
                    text: I18n.tr("OPEN IN SETTINGS")
                    visible: StoreLogic.secondaryAction(detail.actionItem) !== ""
                    armed: visible
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    onAct: detail.triggerSettings()
                    Accessible.onPressAction: detail.triggerSettings()
                }
                Btn {
                    width: parent.width
                    objectName: "toren-store-detail-remove"
                    text: I18n.tr("REMOVE")
                    visible: StoreLogic.isInstalled(detail.actionItem) && !(detail.actionItem.metadata && detail.actionItem.metadata.core === true)
                    armed: visible && detail.busyKey === ""
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    onAct: detail.triggerRemove()
                    Accessible.onPressAction: detail.triggerRemove()
                }
                Btn {
                    width: parent.width
                    objectName: "toren-store-detail-dither"
                    visible: detail.hasDither
                    text: detail.ditherOn ? I18n.tr("DITHER / ON") : I18n.tr("DITHER / OFF")
                    armed: detail.busyKey === ""
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    onAct: detail.ditherOn = !detail.ditherOn
                    Accessible.onPressAction: detail.ditherOn = !detail.ditherOn
                }
            }
            ProgressLine {
                width: parent.width
                visible: detail.busyKey !== "" && detail.busyKey === detail.actionKey
                stage: detail.installStage
                reducedMotion: detail.reducedMotion
            }

            // Provenance: the project's home, named by its site so the reader
            // knows where the click leads, and its community when it has one.
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                topPadding: Tokens.s2
                objectName: "toren-store-detail-links"
                spacing: Tokens.s2
                readonly property string upstreamUrl: String(detail.actionItem.upstream || "")
                readonly property string discordUrl: String(detail.actionItem.discord || "")
                visible: upstreamUrl !== "" || discordUrl !== ""

                LinkChip {
                    objectName: "toren-store-detail-upstream"
                    text: String(parent.upstreamUrl).replace(/^https?:\/\/(www\.)?/, "").split("/")[0]
                    url: parent.upstreamUrl
                    visible: url !== ""
                    label: I18n.tr("Open the project page")
                }

                LinkChip {
                    objectName: "toren-store-detail-discord"
                    text: "Discord"
                    url: parent.discordUrl
                    visible: url !== ""
                    label: I18n.tr("Open the Discord community")
                }
            }
        }
    }

    // RIGHT: everything there is to read, as one scrolling page of blocks.
    Flickable {
        id: reading
        anchors {
            left: panel.right; leftMargin: Tokens.s4
            right: parent.right; rightMargin: Tokens.s5
            top: panel.top; bottom: parent.bottom
        }
        contentHeight: readingColumn.height + Tokens.s5
        opacity: detail.transitionProgress
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Connections {
            target: detail
            function onActionKeyChanged() { reading.contentY = 0; }
        }

        // Row delegate for the bundle component list (used by both tier repeaters).
        Component {
            id: componentDelegate
            Item {
                id: compRow
                required property var modelData
                readonly property string cname: String(modelData.name || "")
                readonly property bool ison: detail.sel[cname] === true
                readonly property bool isinstalled: modelData.installed === true
                width: bundleCol.width
                implicitHeight: rowInfo.implicitHeight + Tokens.s2
                height: implicitHeight

                Rectangle {
                    id: box
                    width: 16
                    height: 16
                    radius: Tokens.radius
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    color: (compRow.ison || compRow.isinstalled) ? Tokens.bone : "transparent"
                    border.width: Tokens.border
                    border.color: (compRow.ison || compRow.isinstalled) ? Tokens.bone : Tokens.line
                    Text {
                        anchors.centerIn: parent
                        visible: compRow.ison || compRow.isinstalled
                        text: "\u2713"
                        color: Tokens.inkOnBone
                        font.family: Tokens.ui
                        font.pixelSize: 11
                    }
                }

                Column {
                    id: rowInfo
                    anchors { left: box.right; leftMargin: Tokens.s3; right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 0
                    Text {
                        width: parent.width
                        text: compRow.cname + (compRow.isinstalled ? I18n.tr("  \u00b7 INSTALLED") : "")
                        color: Tokens.ink
                        font.family: Tokens.mono
                        font.pixelSize: Tokens.fMicro
                        font.letterSpacing: Tokens.trackLabel
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: String(compRow.modelData.summary || "")
                        visible: text !== ""
                        color: Tokens.inkDim
                        font.family: Tokens.ui
                        font.pixelSize: Tokens.fMicro
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }

                HoverHandler { cursorShape: Qt.PointingHandCursor; enabled: !compRow.isinstalled }
                TapHandler { enabled: !compRow.isinstalled; onTapped: detail.toggleSel(compRow.cname) }
            }
        }

        // One labelled block of component rows, used by both tier repeaters. The
        // label sits below the tier mark in the hierarchy: dimmer ink, tighter
        // tracking. An unlabelled section renders as bare rows.
        Component {
            id: groupSectionDelegate
            Column {
                id: groupSection
                required property var modelData
                width: bundleCol.width
                spacing: Tokens.s2

                Text {
                    visible: String(groupSection.modelData.label) !== ""
                    text: I18n.tr(String(groupSection.modelData.label))
                    color: Tokens.inkMuted
                    font.family: Tokens.mono
                    font.pixelSize: Tokens.fMicro
                    font.letterSpacing: Tokens.trackLabel
                    topPadding: Tokens.s1
                }

                Repeater { model: groupSection.modelData.items; delegate: componentDelegate }
            }
        }

        Column {
            id: readingColumn
            width: reading.width
            spacing: Tokens.s3

            Section {
                visible: detail.errorText !== ""
                title: I18n.tr("That did not work")
                border.color: Tokens.alert
                Prose { objectName: "toren-store-detail-error"; text: detail.errorText; color: Tokens.alert }
            }
            Section {
                objectName: "toren-store-detail-foreign-wm"
                visible: StoreLogic.isUnavailable(detail.actionItem)
                title: I18n.tr("Not for this computer")
                Prose { text: StoreLogic.unavailableReason(detail.actionItem) || Tokens.sentence(I18n.tr(StoreLogic.unavailableLabel(detail.actionItem))) }
            }
            Section {
                objectName: "toren-store-detail-pause"
                visible: StoreLogic.isDownloadPaused(detail.actionItem)
                title: I18n.tr("Under construction")
                Prose { text: StoreLogic.downloadPauseReason(detail.actionItem); visible: text !== "" }
            }

            // A large main preview and, when the
            // product ships more than one shot, a thumbnail rail beneath it.
            // Tapping the preview opens the lightbox at full size.
            Item {
                id: gallery
                objectName: "toren-store-detail-screenshots"
                width: parent.width
                height: Math.round(Math.min(width * 0.56, 400)) + (hasRail ? railHeight + Tokens.s2 : 0)
                visible: !detail.isBundle && detail.galleryCount > 0

                readonly property bool hasRail: detail.galleryCount > 1
                readonly property int railHeight: hasRail ? 72 : 0

                ProductMedia {
                    id: mainPreview
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    height: parent.height - gallery.railHeight - (gallery.hasRail ? Tokens.s2 : 0)
                    source: detail.galleryShots[detail.galleryIndex] || ""
                    mode: "plate"
                    surface: detail.actionItem.surface || Tokens.paper
                    active: detail.open

                    HoverHandler { id: previewHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: detail.openLightbox(detail.galleryIndex) }
                    Accessible.role: Accessible.Button
                    Accessible.name: I18n.tr("Preview %1 of %2, expand").arg(detail.galleryIndex + 1).arg(detail.galleryCount)
                    Accessible.onPressAction: detail.openLightbox(detail.galleryIndex)

                    Text {
                        anchors.centerIn: parent
                        visible: mainPreview.front.status === Image.Error
                        text: I18n.tr("This picture could not be loaded")
                        color: Tokens.inkDim
                        font.family: Tokens.ui
                        font.pixelSize: Tokens.fSmall
                    }

                    // An expand mark that brightens on hover, so the preview reads
                    // as tappable rather than a flat picture.
                    Rectangle {
                        anchors { top: parent.top; right: parent.right; margins: Tokens.s3 }
                        width: expandMark.implicitWidth + Tokens.s2 * 2
                        height: expandMark.implicitHeight + Tokens.s1 * 2
                        radius: Tokens.radius
                        color: "#8c000000"
                        border.width: Tokens.border
                        border.color: previewHover.hovered
                                ? Qt.rgba(detail.accentColor.r, detail.accentColor.g, detail.accentColor.b, 0.9)
                                : "#33ffffff"
                        Text {
                            id: expandMark
                            anchors.centerIn: parent
                            text: "\uf065"
                            color: "#e8ffffff"
                            font.family: Tokens.mono
                            font.pixelSize: Tokens.fMicro
                        }
                    }
                }

                Flickable {
                    id: rail
                    visible: gallery.hasRail
                    anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                    height: gallery.railHeight
                    contentWidth: railRow.width
                    contentHeight: height
                    clip: true
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds

                    Row {
                        id: railRow
                        height: parent.height
                        spacing: Tokens.s2

                        Repeater {
                            model: detail.galleryCount

                            delegate: Item {
                                id: thumb
                                required property int index
                                readonly property bool current: detail.galleryIndex === thumb.index
                                width: Math.round(rail.height * 16 / 9)
                                height: rail.height
                                Accessible.role: Accessible.Button
                                Accessible.name: I18n.tr("Show preview %1 of %2").arg(index + 1).arg(detail.galleryCount)
                                Accessible.onPressAction: detail.galleryIndex = thumb.index

                                ProductMedia {
                                    anchors.fill: parent
                                    source: detail.galleryShots[thumb.index] || ""
                                    mode: "cover"
                                    active: detail.open
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    color: "transparent"
                                    border.width: (thumb.current || thumbHover.hovered) ? Tokens.border * 2 : Tokens.border
                                    border.color: thumb.current
                                            ? Qt.rgba(detail.accentColor.r, detail.accentColor.g, detail.accentColor.b, 0.9)
                                            : (thumbHover.hovered ? "#66ffffff" : "#28ffffff")
                                }

                                HoverHandler { id: thumbHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: detail.galleryIndex = thumb.index }
                            }
                        }
                    }
                }
            }

            Section {
                visible: detail.isBundle && detail.components.length > 0
                title: I18n.tr("What is inside")
                Flickable {
                    id: bundleComponents
                    objectName: "toren-store-detail-components"
                    width: parent.width
                    height: Math.min(contentHeight, 380)
                    visible: detail.isBundle && detail.components.length > 0
                    contentWidth: width
                    contentHeight: bundleCol.implicitHeight
                    clip: true
                    interactive: contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: bundleCol
                        width: bundleComponents.width - Tokens.s3
                        spacing: Tokens.s2

                        Text {
                            visible: detail.coreComponents.length > 0
                            text: I18n.tr("CORE")
                            color: Tokens.inkDim
                            font.family: Tokens.mono
                            font.pixelSize: Tokens.fMicro
                            font.letterSpacing: Tokens.trackMark
                        }
                        Repeater { model: detail.coreGroups; delegate: groupSectionDelegate }

                        Text {
                            visible: detail.optionalComponents.length > 0
                            text: I18n.tr("OPTIONAL")
                            color: Tokens.inkDim
                            font.family: Tokens.mono
                            font.pixelSize: Tokens.fMicro
                            font.letterSpacing: Tokens.trackMark
                            topPadding: Tokens.s2
                        }
                        Repeater { model: detail.optionalGroups; delegate: groupSectionDelegate }
                    }

                    Rectangle {
                        id: scrollThumb
                        width: 3
                        radius: 1.5
                        color: bundleComponents.moving ? Tokens.inkDim : Tokens.line
                        visible: bundleComponents.interactive
                        x: bundleComponents.width - width
                        height: Math.max(30, bundleComponents.height * bundleComponents.height / Math.max(1, bundleComponents.contentHeight))
                        y: bundleComponents.contentY + (bundleComponents.contentHeight > bundleComponents.height
                            ? (bundleComponents.contentY / (bundleComponents.contentHeight - bundleComponents.height)) * (bundleComponents.height - scrollThumb.height)
                            : 0)
                        Behavior on color { ColorAnimation { duration: Tokens.snap } }
                    }
                }
            }

            Section {
                visible: descriptionText.text !== ""
                title: I18n.tr("Description")
                Prose {
                    id: descriptionText
                    objectName: "toren-store-detail-description"
                    text: String(detail.actionItem.description || detail.actionItem.summary || "")
                }
                Flow {
                    objectName: "toren-store-detail-tags"
                    width: parent.width
                    spacing: Tokens.s2
                    visible: detail.tags.length > 0

                    Repeater {
                        model: detail.tags

                        delegate: Rectangle {
                            required property string modelData
                            width: tagLabel.implicitWidth + Tokens.s3 * 2
                            height: tagLabel.implicitHeight + Tokens.s2
                            radius: Tokens.radius
                            color: Tokens.tint5

                            Text {
                                id: tagLabel
                                anchors.centerIn: parent
                                text: parent.modelData
                                color: Tokens.inkDim
                                font.family: Tokens.ui
                                font.pixelSize: Tokens.fMicro
                            }
                        }
                    }
                }
            }

            // A community plugin is unreviewed third-party code that runs in the
            // shell with the user's permissions, so warn before trust. House
            // style: hairline frame, dim ink, a warning mark, no colour.
            Rectangle {
                objectName: "toren-store-detail-community-warning"
                width: parent.width
                visible: detail.isCommunityPlugin
                implicitHeight: communityWarningRow.implicitHeight + Tokens.s3 * 2
                height: implicitHeight
                radius: Tokens.radius
                color: "transparent"
                border.width: Tokens.border
                border.color: Tokens.line

                Row {
                    id: communityWarningRow
                    anchors {
                        left: parent.left; leftMargin: Tokens.s3
                        right: parent.right; rightMargin: Tokens.s3
                        verticalCenter: parent.verticalCenter
                    }
                    spacing: Tokens.s3

                    Text {
                        id: communityWarningMark
                        text: "\uf071"
                        color: Tokens.inkDim
                        font.family: Tokens.mono
                        font.pixelSize: Tokens.fBody
                    }

                    Text {
                        width: parent.width - communityWarningMark.width - parent.spacing
                        text: I18n.tr("Community plugin. Toren does not review or maintain it: it runs inside your shell with your permissions, so inspect its code before you trust it.")
                        color: Tokens.inkDim
                        font.family: Tokens.ui
                        font.pixelSize: Tokens.fSmall
                        wrapMode: Text.Wrap
                    }
                }
            }

            Section {
                visible: detail.facts.length > 0
                title: I18n.tr("Additional information")
                Grid {
                    id: factGrid
                    objectName: "toren-store-detail-metadata"
                    width: parent.width
                    columns: Math.max(1, Math.floor(width / 200))
                    rowSpacing: Tokens.s4
                    Repeater {
                        model: detail.facts
                        delegate: Column {
                            id: fact
                            required property var modelData
                            width: Math.floor(factGrid.width / factGrid.columns)
                            spacing: 2
                            Text {
                                text: fact.modelData.label
                                color: Tokens.ink
                                font.family: Tokens.ui
                                font.pixelSize: Tokens.fSmall
                                font.weight: Font.DemiBold
                            }
                            Text {
                                width: parent.width - Tokens.s3
                                text: fact.modelData.value
                                textFormat: Text.PlainText
                                color: Tokens.inkDim
                                font.family: Tokens.ui
                                font.pixelSize: Tokens.fSmall
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
                Flow {
                    objectName: "toren-store-detail-more-links"
                    width: parent.width
                    topPadding: Tokens.s2
                    spacing: Tokens.s2
                    visible: detail.moreLinks.length > 0
                    Repeater {
                        model: detail.moreLinks
                        delegate: LinkChip {
                            required property var modelData
                            text: I18n.tr(StoreLogic.linkLabel(modelData.kind))
                            label: text
                            url: String(modelData.url)
                        }
                    }
                }
            }
        }
    }

    ProductCover {
        id: cover
        objectName: "toren-store-detail-cover"
        x: detail.mix(detail.effectiveOrigin.x, detail.targetX)
        y: detail.mix(detail.effectiveOrigin.y, detail.targetY)
        width: detail.mix(detail.effectiveOrigin.width, detail.targetWidth)
        height: detail.mix(detail.effectiveOrigin.height, detail.targetHeight)
        opacity: detail.transitionProgress
        item: detail.actionItem
    }

    // Lightbox: a tapped screenshot fills the page so it can actually be
    // read, with a shot counter and prev/next; a tap on the backdrop or Escape
    // (via the app) closes it. Declared last so it sits above it.
    Item {
        objectName: "toren-store-detail-lightbox"
        anchors.fill: parent
        visible: detail.lightboxOpen
        z: 5

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.92)
            TapHandler { onTapped: detail.closeLightbox() }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
        }

        ProductMedia {
            anchors.fill: parent
            anchors.margins: Tokens.s7
            // Held on a real shot even while closed: clearing the source on close
            // throws the decode away, so every reopen repaints from blank and
            // reads as a flicker. The parent's visibility is the gate.
            source: detail.galleryShots[Math.max(0, detail.lightboxIndex)] || ""
            mode: "view"
            active: detail.lightboxOpen
        }

        Text {
            anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: Tokens.s5 }
            text: String(detail.lightboxIndex + 1) + " / " + String(detail.galleryCount)
            color: Tokens.ink
            font.family: Tokens.mono
            font.pixelSize: Tokens.fMicro
            font.letterSpacing: Tokens.trackLabel
        }

        Btn {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter; leftMargin: Tokens.s4 }
            text: I18n.tr("PREV")
            visible: detail.galleryCount > 1
            armed: visible
            onAct: detail.stepLightbox(-1)
            Accessible.role: Accessible.Button
            Accessible.name: I18n.tr("Previous screenshot")
            Accessible.onPressAction: detail.stepLightbox(-1)
        }

        Btn {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: Tokens.s4 }
            text: I18n.tr("NEXT")
            visible: detail.galleryCount > 1
            armed: visible
            onAct: detail.stepLightbox(1)
            Accessible.role: Accessible.Button
            Accessible.name: I18n.tr("Next screenshot")
            Accessible.onPressAction: detail.stepLightbox(1)
        }
    }
}
