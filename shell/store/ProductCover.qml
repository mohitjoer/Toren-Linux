import QtQuick
import Quickshell
import qs.Ui.Singletons
import "lib/store.js" as StoreLogic

// A product's face: a square well with the app's own icon, a symbol for the kind
// of product, or its initials; catalogue art fills the well when it exists.
Item {
    id: cover

    required property var item
    property bool plain: false          // no well behind the icon
    property bool active: true

    // The catalogue shows a product as its author made it: `art` is the dithered
    // bake and `artRaw` the colour original, so browse leads with the colour and
    // the dither is what a detail view (or the install) opts into.
    readonly property string coverArt: {
        const raw = String(item && item.artRaw || "");
        return raw.length > 0 ? raw : String(item && item.art || "");
    }
    readonly property bool hasArtwork: cover.coverArt !== ""
    readonly property bool hasIdentity: Boolean(item && (item.id || item.name))
    readonly property string symbol: StoreLogic.kindSymbol(item)

    // Every place the product's own icon may live, best first. A path that turns
    // out not to exist fails to load and the next one is tried; past the last one
    // a symbol or the initials stand in. A generic theme icon is never used:
    // the same picture on many products tells the reader nothing.
    readonly property var iconSources: {
        if (cover.hasArtwork || !item || !item.id)
            return [];
        const out = [];
        const add = function(name) {
            const s = String(name || "").trim();
            if (s === "")
                return;
            const path = s.startsWith("/") || s.indexOf("://") > 0 ? s : Quickshell.iconPath(s, true);
            if (path && out.indexOf(path) < 0)
                out.push(path);
        };
        const id = String(item.id);
        add(item.icon);
        // Flathub's own icons, already on disk with flatpak's app list; its site
        // has them for a computer without that list. A package that is on Flathub
        // too names its twin there.
        const twin = StoreLogic.isFlatpak(item) ? id : String(item.metadata && item.metadata.flathub || "");
        const online = twin !== "" ? "https://dl.flathub.org/repo/appstream/x86_64/icons/128x128/" + twin + ".png" : "";
        const data = Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share");
        // Some apps still go by their old "name.desktop" id there.
        (twin !== "" ? [twin + ".png", twin + ".desktop.png"] : []).forEach(function(file) {
            const tail = "/flatpak/appstream/flathub/x86_64/active/icons/128x128/" + file;
            add("file://" + data + tail);
            add("file:///var/lib" + tail);
        });
        if (cover.symbol !== "")
            return out;
        const names = [id, StoreLogic.displayName(item).toLowerCase()];
        const alias = ({
            "ghostty": "com.mitchellh.ghostty",
            "pavucontrol": "multimedia-volume-control",
            "neovim": "nvim"
        })[id];
        if (alias)
            names.push(alias);
        names.forEach(function(name) {
            const entry = DesktopEntries.heuristicLookup(name);
            if (entry && entry.icon)
                add(entry.icon);
            add(name);
        });
        add(online);
        return out;
    }
    property int iconIndex: 0
    onIconSourcesChanged: iconIndex = 0
    readonly property string appIcon: iconIndex < iconSources.length ? iconSources[iconIndex] : ""
    property alias iconReady: glyph.ready

    clip: true
    Accessible.role: Accessible.Graphic
    Accessible.ignored: !cover.hasIdentity
    Accessible.name: [
        StoreLogic.displayName(item),
        String(item && (item.categoryName || item.category) || ""),
        StoreLogic.statusLabels(item).map(s => I18n.tr(s)).join(", ")
    ].filter(Boolean).join(", ")

    Rectangle {
        anchors.fill: parent
        radius: Tokens.radiusCard
        visible: !cover.plain
        color: Tokens.tint5
    }

    Image {
        id: glyph
        objectName: "toren-store-cover-icon"
        readonly property bool ready: status === Image.Ready
        anchors.centerIn: parent
        width: Math.round(Math.min(cover.width, cover.height) * (cover.plain ? 1 : 0.7))
        height: width
        source: cover.appIcon
        visible: ready
        sourceSize: Qt.size(128, 128)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
        onStatusChanged: if (status === Image.Error) Qt.callLater(cover.nextIcon, String(source))
    }
    // Deferred, and only for the source that failed: moving on inside the status
    // handler would re-enter the image's own source binding.
    function nextIcon(failed) {
        if (failed === String(glyph.source) && iconIndex < iconSources.length)
            iconIndex++;
    }

    Text {
        anchors.centerIn: parent
        visible: !cover.hasArtwork && cover.appIcon === "" && cover.hasIdentity
        text: glyphName !== "" ? glyphName : StoreLogic.initials(cover.item, StoreLogic.displayName(cover.item))
        // An app without an icon of its own stands under its topic's symbol.
        readonly property string glyphName: cover.symbol || StoreLogic.topicSymbol(cover.item)
        color: glyphName !== "" ? Tokens.sun : Tokens.inkDim
        font.family: glyphName !== "" ? "Material Symbols Rounded" : Tokens.display
        font.pixelSize: Math.round(Math.min(cover.width, cover.height) * (glyphName !== "" ? (cover.plain ? 0.8 : 0.52) : (cover.plain ? 0.5 : 0.34)))
        font.weight: glyphName !== "" ? Font.Normal : Font.DemiBold
    }

    ProductMedia {
        anchors.fill: parent
        visible: cover.hasArtwork
        source: cover.coverArt
        mode: "cover"
        active: cover.active
    }
}
