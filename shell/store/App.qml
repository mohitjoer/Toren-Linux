pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import "Singletons"
import "lib/store.js" as StoreLogic

Rectangle {
    id: app

    implicitWidth: 1180
    implicitHeight: 760
    color: Tokens.paper
    focus: true

    property string view: "discover"
    property string categoryID: ""
    property string query: ""
    property bool searchOpen: false
    property string providerFilter: ""
    property string pluginFilter: ""
    property string topicFilter: ""
    property string selectedKey: ""
    property string libraryFilter: ""
    // What the home page lists, held as keys from the moment it is opened: an
    // install changes a tile's button, never which tiles are there.
    property var homeKeys: ({ slides: [], tiles: [], shelves: [] })
    readonly property bool showAbout: view === "about" && !app.searching
    readonly property bool showHome: view === "discover" && categoryID === "" && !app.searching
    readonly property var itemsByKey: {
        const out = {};
        app.searchableItems.forEach(item => out[StoreLogic.itemKey(item)] = item);
        return out;
    }
    function liveItems(keys) { return keys.map(key => app.itemsByKey[key]).filter(Boolean); }
    function layOutHome() {
        app.homeKeys = StoreLogic.home(app.searchableItems.filter(item => app.itemForKey(StoreLogic.itemKey(item), Store.items) !== null), app.discoverSeed);
    }
    function focusPage() { if (app.showAbout) aboutPage.forceActiveFocus(); else if (app.showHome) homePage.forceActiveFocus(); else productGrid.forceActiveFocus(); }
    // Focusing the empty field changes nothing yet; typing does, and then the
    // whole store is searched, whatever page the reader was on.
    readonly property bool searching: app.searchOpen && app.query.trim() !== ""
    property var detailItem: null
    property bool detailOpen: false
    property real gridOffset: 0
    property var searchContext: null
    property var detailContext: null
    property rect detailOriginRect: Qt.rect(0, 0, 0, 0)
    property bool reducedMotion: performance.lowPowerMode || performance.reduceMotion
    readonly property bool catalogLoading: Store.loading && Store.items.length === 0
    readonly property bool catalogError: !Store.loading && Store.items.length === 0 && Store.error !== ""
    // A nav-open (from `toren-store open` / `settings`) can arrive before the
    // catalogue's categories load, with nothing to validate the route against;
    // stash it and apply once the categories arrive so the store lands right.
    property string pendingRoute: ""
    onNavigationCategoriesChanged: if (app.pendingRoute !== "" && app.validRoute(app.pendingRoute.split(":")[0])) app.openRoute(app.pendingRoute)

    // The catalogue plus whatever search found for the typed query that the shelf
    // does not already hold.
    readonly property var searchableItems: Store.items.concat(Store.found.filter(hit =>
            !Store.items.some(item => item.category === hit.category && item.id === hit.id))).map(item => {
        const copy = {};
        Object.keys(item).forEach(key => copy[key] = item[key]);
        const category = Store.category(item.category);
        copy.categoryName = category ? category.name : item.category;
        return copy;
    })
    // Decor is one tab over three picture catalogues: the decor art itself, the
    // launcher's hero art, and the fastfetch emblems. They stay separate
    // categories because they install into different folders, but the header
    // shows one plate and the subtab strip switches between them.
    readonly property var decorFamily: ["decors", "launcher-images", "fastfetch-emblems"]
    readonly property var navigationCategories: StoreLogic.sortCategories(Store.categories)
            .filter(category => Number(category.count || 0) > 0
                    && app.decorFamily.indexOf(String(category.id || "")) <= 0)
    // Discover rotates daily: the day number seeds the hero pick and the order in
    // StoreLogic.collection, so the landing holds still while you browse but
    // changes each day. Absent on category/search/library views, which ignore it.
    readonly property int discoverSeed: Math.floor(Date.now() / 86400000)
    // The library leads with what waits for an update. Split and joined, not
    // sorted: the engine's sort does not keep equal items in order.
    readonly property var collection: app.view === "library" && !app.searching
            ? app.listed.filter(item => item.updateAvailable === true).concat(app.listed.filter(item => item.updateAvailable !== true))
            : app.listed
    readonly property var listed: StoreLogic.collection(searchableItems, {
        view: app.searching ? "discover" : view,
        categoryID: app.searching ? "" : (app.view === "library" ? app.libraryFilter : categoryID),
        query: query,
        provider: app.themesBrowse && app.providerFilter !== "" && app.providerFilter !== "__mine__" ? app.providerFilter : "",
        installedOnly: app.themesBrowse && app.providerFilter === "__mine__",
        topic: app.appsBrowse ? app.topicFilter : "",
        pluginKind: app.pluginsBrowse ? app.pluginFilter : "",
        seed: app.discoverSeed
    })
    readonly property var selectedItem: itemForKey(selectedKey, collection)
    readonly property var resolvedDetail: detailItem
            ? StoreLogic.withDetails(itemForKey(StoreLogic.itemKey(detailItem), searchableItems) || detailItem,
                    Store.details[StoreLogic.itemKey(detailItem)])
            : null
    readonly property int selectedIndex: indexForKey(selectedKey, collection)
    readonly property int updateCount: Store.items.filter(item => item.updateAvailable === true).length
    readonly property string pageTitle: {
        if (app.searching)
            return I18n.tr("Results for “%1”").arg(app.query.trim());
        if (app.view === "library")
            return I18n.tr("Library");
        if (app.view === "about")
            return I18n.tr("About");
        const category = Store.category(app.categoryID);
        return category ? I18n.tr(String(category.name || category.id)) : "";
    }
    // The Themes category browses per provider through a subtab strip; the filter
    // narrows the collection to one provider or to the installed library.
    // The backend calls it "themes"; "colorschemes" is kept as an alias so a mixed catalogue still browses.
    readonly property bool themesBrowse: (app.categoryID === "themes" || app.categoryID === "colorschemes") && app.view === "discover" && !app.searching
    // The Decor tab browses its three catalogues through the same strip; here a
    // plate is a category, so picking one simply routes to it.
    readonly property bool decorBrowse: app.decorFamily.indexOf(app.categoryID) >= 0
            && app.view === "discover" && !app.searching
    readonly property var decorTabs: {
        var out = [];
        var cats = Store.categories;
        for (var i = 0; i < app.decorFamily.length; i++) {
            for (var j = 0; j < cats.length; j++) {
                if (String(cats[j].id) !== app.decorFamily[i] || Number(cats[j].count || 0) <= 0)
                    continue;
                out.push({ "key": String(cats[j].id), "label": String(cats[j].name || cats[j].id) });
            }
        }
        return out;
    }
    // The Plugins category browses through the same strip: ALL / BAR / DESKTOP,
    // where BAR is the plugins hosted on the bar (topbarGlyph) and DESKTOP is
    // everything else. The filter narrows the collection by StoreLogic.pluginKind.
    readonly property bool pluginsBrowse: app.categoryID === "plugins" && app.view === "discover" && !app.searching
    readonly property var pluginTabs: [
        { "key": "bar", "label": I18n.tr("Bar") },
        { "key": "desktop", "label": I18n.tr("Desktop") }
    ]
    // Apps browse by topic, only those that have any.
    readonly property bool appsBrowse: app.categoryID === "apps" && app.view === "discover" && !app.searching
    readonly property var topicTabs: StoreLogic.appTopics()
            .filter(topic => Store.items.some(item => item.metadata && item.metadata.topic === topic.key))
            .map(topic => ({ "key": topic.key, "label": I18n.tr(topic.label) }))
    readonly property bool libraryBrowse: app.view === "library" && !app.searching
    readonly property var libraryTabs: app.navigationCategories
            .filter(category => Store.items.some(item => item.category === category.id && StoreLogic.isInstalled(item)))
            .map(category => ({ "key": String(category.id), "label": I18n.tr(String(category.name || category.id)) }))
    readonly property var themeProviders: {
        var seen = ({});
        var out = [];
        var its = Store.items;
        for (var i = 0; i < its.length; i++) {
            if (its[i].category !== "themes" && its[i].category !== "colorschemes")
                continue;
            var pv = (its[i].metadata && its[i].metadata.provider) ? its[i].metadata.provider : "Community";
            if (!seen[pv]) { seen[pv] = true; out.push(pv); }
        }
        out.sort();
        return out;
    }
    readonly property int themeInstallable: {
        if (!app.themesBrowse || app.providerFilter === "" || app.providerFilter === "__mine__")
            return 0;
        var n = 0;
        var its = Store.items;
        for (var i = 0; i < its.length; i++) {
            var it = its[i];
            if (it.category !== "themes" && it.category !== "colorschemes")
                continue;
            var pv = (it.metadata && it.metadata.provider) ? it.metadata.provider : "Community";
            if (pv === app.providerFilter && it.installed !== true && it.downloadPaused !== true
                    && it.unavailable !== true)
                n++;
        }
        return n;
    }

    function itemForKey(key, items) {
        const source = Array.isArray(items) ? items : [];
        for (let i = 0; i < source.length; i++)
            if (StoreLogic.itemKey(source[i]) === key)
                return source[i];
        return null;
    }

    function indexForKey(key, items) {
        const source = Array.isArray(items) ? items : [];
        for (let i = 0; i < source.length; i++)
            if (StoreLogic.itemKey(source[i]) === key)
                return i;
        return -1;
    }
    function providerItems(provider) {
        var out = [];
        var its = Store.items;
        for (var i = 0; i < its.length; i++) {
            var it = its[i];
            if (it.category !== "themes" && it.category !== "colorschemes")
                continue;
            var pv = (it.metadata && it.metadata.provider) ? it.metadata.provider : "Community";
            if (pv === provider)
                out.push(it);
        }
        return out;
    }

    function reconcileSelection(fallbackIndex) {
        selectedKey = StoreLogic.selectionKey(collection, selectedKey,
                                                fallbackIndex === undefined ? 0 : fallbackIndex);
    }

    function validRoute(route) {
        if (route === "discover" || route === "library" || route === "about")
            return true;
        return Store.categories.some(category => category.id === route);
    }

    function currentFocusObject() {
        return app.Window.window ? app.Window.window.activeFocusItem : null;
    }

    function snapshotContext() {
        return {
            view: view,
            categoryID: categoryID,
            query: query,
            selectedKey: selectedKey,
            gridOffset: productGrid.contentY,
            focusObject: currentFocusObject()
        };
    }

    function restoreContext(context) {
        if (!context)
            return;
        view = context.view;
        categoryID = context.categoryID;
        query = context.query;
        selectedKey = context.selectedKey;
        gridOffset = context.gridOffset;
        Qt.callLater(function() {
            app.reconcileSelection(0);
            Qt.callLater(function() {
                productGrid.restoreOffset(context.gridOffset);
                app.gridOffset = productGrid.contentY;
                if (context.focusObject && context.focusObject.forceActiveFocus)
                    context.focusObject.forceActiveFocus();
                else
                    app.focusPage();
            });
        });
    }

    // A route is a page, or "apps:games" for one topic of the Apps page.
    function openRoute(target) {
        const route = String(target).split(":")[0];
        if (!validRoute(route)) {
            app.pendingRoute = target;
            return;
        }
        app.topicFilter = String(target).split(":")[1] || "";
        app.pendingRoute = "";
        app.providerFilter = "";
        app.pluginFilter = "";
        app.libraryFilter = "";
        detailClear.stop();
        detailOpen = false;
        detailItem = null;
        detailContext = null;
        searchOpen = false;
        searchContext = null;
        query = "";
        if (route === "discover" || route === "library" || route === "about") {
            view = route;
            categoryID = "";
        } else {
            view = "discover";
            categoryID = route;
        }
        if (route === "discover")
            layOutHome();
        reconcileSelection(0);
        Qt.callLater(function() { app.focusPage(); });
    }

    function selectKey(key) {
        selectedKey = StoreLogic.selectionKey(collection, key, 0);
    }

    function coverRect(key) {
        if (app.showHome)
            return Qt.rect(0, 0, 0, 0);
        const rect = productGrid.cellRectFor(key);
        if (rect.width === 0)
            return Qt.rect(0, 0, 0, 0);
        const point = productGrid.mapToItem(productDetail, rect.x, rect.y);
        return Qt.rect(point.x, point.y, rect.width, rect.height);
    }

    function openSelectedDetail() { openDetail(selectedItem); }

    function openDetail(item) {
        if (!item)
            return;
        detailClear.stop();
        detailContext = snapshotContext();
        detailOriginRect = coverRect(StoreLogic.itemKey(item));
        detailItem = item;
        detailOpen = true;
        Store.loadDetails(item);
        Qt.callLater(function() { productDetail.focusInitialAction(); });
    }

    function closeDetail() {
        if (!detailOpen)
            return;
        const context = detailContext;
        detailOpen = false;
        detailContext = null;
        restoreContext(context);
        if (reducedMotion)
            detailItem = null;
        else
            detailClear.restart();
    }

    function enterSearch() {
        if (searchOpen)
            return;
        searchContext = snapshotContext();
        searchOpen = true;
        reconcileSelection(0);
    }

    function searchFor(value) {
        enterSearch();
        query = value;
        reconcileSelection(0);
    }

    function exitSearch() {
        if (!searchOpen)
            return;
        const context = searchContext;
        searchOpen = false;
        searchContext = null;
        query = "";
        restoreContext(context);
    }

    function escapeLayer() {
        if (detailOpen && productDetail.lightboxOpen)
            productDetail.closeLightbox();
        else if (detailOpen)
            closeDetail();
        else if (searchOpen)
            exitSearch();
        else if (view !== "discover" || categoryID !== "")
            openRoute("discover");
    }

    function requestQuit() {
        // An in-flight install runs a backend transaction that is not safe to
        // interrupt: poll until the store is idle, then quit.
        if (Store.busyKey !== "") {
            if (!quitArm.running)
                quitArm.start();
            return;
        }
        quitArm.stop();
        // Stop our child processes and defer the quit past this event, so the QML
        // engine tears down with nothing in flight. Quitting straight out of the
        // window close handler races that teardown into a pure-virtual crash.
        Store.shutdown();
        Qt.callLater(Qt.quit);
    }

    onQueryChanged: Store.search(app.query)
    onCollectionChanged: reconcileSelection(0)
    onSearchableItemsChanged: {
        if (homeKeys.shelves.length === 0 && Store.items.length > 0)
            layOutHome();
        reconcileSelection(0);
        if (detailItem)
            detailItem = itemForKey(StoreLogic.itemKey(detailItem), searchableItems) || detailItem;
    }
    Component.onCompleted: Qt.callLater(function() { app.focusPage(); })

    Keys.onEscapePressed: event => {
        escapeLayer();
        event.accepted = true;
    }
    Keys.onPressed: event => {
        if (event.text === "/" && event.modifiers === Qt.NoModifier) {
            header.focusSearch();
        } else if (!detailOpen && !showHome && !showAbout && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
            openSelectedDetail();
        } else {
            return;
        }
        event.accepted = true;
    }

    Shortcut { sequence: "Ctrl+K"; onActivated: header.focusSearch() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: app.requestQuit() }

    Timer { id: quitArm; interval: 400; repeat: true; onTriggered: app.requestQuit() }
    Timer {
        id: detailClear
        interval: Tokens.swap
        onTriggered: app.detailItem = null
    }

    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config"))
              + "/toren/performance.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        JsonAdapter {
            id: performance
            property bool lowPowerMode: false
            property bool reduceMotion: false
        }
    }

    StoreHeader {
        id: header
        objectName: "toren-store-header"
        anchors { left: parent.left; top: parent.top; right: parent.right }
        height: implicitHeight
        query: app.query
        aboutOpen: app.showAbout
        offline: Store.offline
        searchActive: app.searching
        resultCount: app.collection.length
        onAboutRequested: app.openRoute(app.showAbout ? "discover" : "about")
        onQueryEdited: value => app.searchFor(value)
        onSearchActivated: app.enterSearch()
        onSearchEscaped: app.exitSearch()
    }
    StoreRail {
        id: rail
        objectName: "toren-store-rail"
        anchors { left: parent.left; top: header.bottom; bottom: parent.bottom }
        width: implicitWidth
        view: app.view
        categoryID: app.categoryID
        categories: app.navigationCategories
        updateCount: app.updateCount
        searchActive: app.searching
        onRouteRequested: (routeView, routeCategory) => app.openRoute(routeCategory || routeView)
    }

    // The page sits on its own sheet, rounded where it meets the bar and the rail.
    Rectangle {
        id: sheet
        anchors { left: rail.right; top: header.bottom; right: parent.right; bottom: parent.bottom }
        color: Tokens.paperLift
        topLeftRadius: Tokens.radiusCard
        border.width: 0
    }

    HomePage {
        id: homePage
        objectName: "toren-store-home"
        anchors.fill: sheet
        visible: app.showHome && !app.catalogLoading && !app.catalogError
        enabled: !app.detailOpen
        slides: app.liveItems(app.homeKeys.slides)
        tiles: app.liveItems(app.homeKeys.tiles)
        shelves: app.homeKeys.shelves.map(shelf => ({ title: shelf.title, route: shelf.route, items: app.liveItems(shelf.keys) }))
        busyKey: Store.busyKey
        installStage: Store.installStage
        installErrorKey: Store.installErrorKey
        reducedMotion: app.reducedMotion
        onInstallRequested: item => Store.install(item)
        onDetailsRequested: item => app.openDetail(item)
        onRouteRequested: route => app.openRoute(route)
    }

    Item {
        id: pageHead
        anchors { left: sheet.left; top: sheet.top; right: sheet.right }
        height: 64
        visible: app.showAbout || (!app.showHome && !app.catalogLoading && !app.catalogError)

        Row {
            anchors { left: parent.left; leftMargin: Tokens.s5; bottom: parent.bottom; bottomMargin: Tokens.s3 }
            spacing: Tokens.s2
            Text {
                id: pageTitleText
                text: app.pageTitle
                textFormat: Text.PlainText
                width: Math.min(implicitWidth, pageHead.width * 0.6)
                elide: Text.ElideRight
                color: Tokens.ink
                font.family: Tokens.display
                font.pixelSize: Tokens.fValue
                font.weight: Font.DemiBold
            }
            Text {
                anchors.baseline: pageTitleText.baseline
                visible: !app.showAbout
                text: app.searching && Store.searching ? I18n.tr("searching…") : String(app.collection.length)
                color: Tokens.inkFaint
                font.family: Tokens.ui
                font.pixelSize: Tokens.fSmall
            }
        }
        Btn {
            objectName: "toren-store-library-update"
            anchors { right: parent.right; rightMargin: Tokens.s5; bottom: parent.bottom; bottomMargin: Tokens.s3 }
            visible: app.libraryBrowse
            text: app.updateCount > 0 ? I18n.tr("UPDATE ALL")
                    : (Store.refreshing ? I18n.tr("CHECKING") : I18n.tr("CHECK FOR UPDATES"))
            primary: app.updateCount > 0
            armed: Store.busyKey === "" && !Store.refreshing
            onAct: app.updateCount > 0 ? Store.updateAll() : Store.refresh(true)
            Accessible.role: Accessible.Button
            Accessible.name: text
            Accessible.onPressAction: if (armed) act()
        }
    }
    ProviderTabs {
        id: providerTabs
        objectName: "toren-store-provider-tabs"
        anchors { left: sheet.left; top: pageHead.bottom; right: sheet.right }
        readonly property bool shown: app.themesBrowse || app.decorBrowse || app.pluginsBrowse || app.libraryBrowse || app.appsBrowse
        height: shown ? implicitHeight : 0
        visible: shown
        providers: app.themesBrowse ? app.themeProviders
                   : (app.appsBrowse ? app.topicTabs : app.libraryBrowse ? app.libraryTabs : (app.pluginsBrowse ? app.pluginTabs : app.decorTabs))
        active: app.themesBrowse ? app.providerFilter
                : (app.appsBrowse ? app.topicFilter : app.libraryBrowse ? app.libraryFilter : (app.pluginsBrowse ? app.pluginFilter : app.categoryID))
        // Themes and Plugins each browse one catalogue, so both offer an All
        // plate; Themes also offers the installed library, while Decor's plates
        // are whole catalogues so it offers neither.
        allLabel: !app.decorBrowse ? I18n.tr("All") : ""
        trailingLabel: app.themesBrowse ? I18n.tr("My themes") : ""
        trailingKey: app.themesBrowse ? "__mine__" : ""
        installableCount: app.themesBrowse ? app.themeInstallable : 0
        busy: Store.busyKey !== ""
        onPicked: filter => {
            if (app.decorBrowse) {
                app.openRoute(filter);
                Qt.callLater(function() { app.focusPage(); });
                return;
            }
            if (app.libraryBrowse) {
                app.libraryFilter = filter;
                app.reconcileSelection(0);
                Qt.callLater(function() { app.focusPage(); });
                return;
            }
            if (app.appsBrowse) {
                app.topicFilter = filter;
                app.reconcileSelection(0);
                Qt.callLater(function() { app.focusPage(); });
                return;
            }
            if (app.pluginsBrowse) {
                app.pluginFilter = filter;
                app.reconcileSelection(0);
                Qt.callLater(function() { app.focusPage(); });
                return;
            }
            app.providerFilter = filter;
            app.reconcileSelection(0);
            Qt.callLater(function() { app.focusPage(); });
        }
        onInstallAll: Store.installAll(app.providerItems(app.providerFilter))
    }

    ProductGrid {
        id: productGrid
        objectName: "toren-store-grid"
        anchors { left: sheet.left; top: providerTabs.bottom; topMargin: Tokens.s1; right: sheet.right; bottom: sheet.bottom }
        visible: !app.showHome && !app.showAbout
        list: app.libraryBrowse
        items: app.collection
        selectedKey: app.selectedKey
        reducedMotion: app.reducedMotion
        enabled: !app.detailOpen
        mixed: app.searching || app.categoryID === ""
        busyKey: Store.busyKey
        installStage: Store.installStage
        installErrorKey: Store.installErrorKey
        onInstallRequested: item => Store.install(item)
        onSelectionRequested: item => app.selectKey(StoreLogic.itemKey(item))
        onActivated: item => {
            app.selectKey(StoreLogic.itemKey(item));
            app.openSelectedDetail();
        }
    }

    AboutPage {
        id: aboutPage
        objectName: "toren-store-about"
        anchors { left: sheet.left; top: pageHead.bottom; right: sheet.right; bottom: sheet.bottom }
        visible: app.showAbout
        version: Store.version
        itemCount: Store.items.length
    }

    // initial catalogue fetch: show progress, never the empty plate, so a slow
    // network never reads as "there is nothing here".
    Column {
        id: loadingState
        anchors.centerIn: sheet
        spacing: Tokens.s4
        visible: app.catalogLoading && !app.showAbout
        z: 2

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: I18n.tr("Loading the store")
            color: Tokens.inkDim
            font.family: Tokens.ui
            font.pixelSize: Tokens.fRow
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 220
            height: 2
            color: Tokens.lineSoft
            clip: true

            Rectangle {
                width: 74
                height: parent.height
                radius: 1
                color: Tokens.sun
                x: app.reducedMotion ? (parent.width - width) / 2 : -width
                XAnimator on x {
                    from: -74
                    to: 220
                    duration: 1100
                    loops: Animation.Infinite
                    running: loadingState.visible && !app.reducedMotion
                }
            }
        }
    }

    // catalogue source failed with nothing cached to fall back on.
    Column {
        anchors.centerIn: sheet
        spacing: Tokens.s3
        visible: app.catalogError && !app.showAbout
        z: 2

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: I18n.tr("The store could not be loaded")
            color: Tokens.ink
            font.family: Tokens.ui
            font.pixelSize: Tokens.fRow
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(productGrid.width - Tokens.s7 * 2, 420)
            text: Store.error
            visible: text !== ""
            horizontalAlignment: Text.AlignHCenter
            color: Tokens.inkDim
            font.family: Tokens.ui
            font.pixelSize: Tokens.fSmall
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }

        Btn {
            anchors.horizontalCenter: parent.horizontalCenter
            text: I18n.tr("RETRY")
            armed: true
            onAct: Store.refresh(true)
            Accessible.role: Accessible.Button
            Accessible.name: text
            Accessible.onPressAction: Store.refresh(true)
        }
    }

    Column {
        anchors.centerIn: sheet
        spacing: Tokens.s3
        visible: (app.showHome ? app.homeKeys.shelves.length === 0 : app.collection.length === 0) && !app.showAbout && !app.catalogLoading && !app.catalogError
        z: 2

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: app.view === "library" ? I18n.tr("Nothing installed from the store yet")
                  : (app.searching ? (Store.searching ? I18n.tr("Searching…") : I18n.tr("Nothing found for “%1”").arg(app.query.trim())) : I18n.tr("Nothing here yet"))
            color: Tokens.inkDim
            font.family: Tokens.ui
            font.pixelSize: Tokens.fRow
        }

        Btn {
            anchors.horizontalCenter: parent.horizontalCenter
            text: I18n.tr("Browse the store")
            visible: app.view === "library"
            armed: visible
            onAct: app.openRoute("discover")
            Accessible.role: Accessible.Button
            Accessible.name: text
            Accessible.onPressAction: app.openRoute("discover")
        }
    }

    ProductDetail {
        id: productDetail
        objectName: "toren-store-detail"
        anchors.fill: sheet
        z: 20
        item: app.resolvedDetail
        open: app.detailOpen
        originRect: app.detailOriginRect
        busyKey: Store.busyKey
        installStage: Store.installStage
        installErrorKey: Store.installErrorKey
        installError: Store.installError
        reducedMotion: app.reducedMotion
        onCloseRequested: app.closeDetail()
        onInstallRequested: (item, dither, components) => Store.install(item, dither, components)
        onRetryRequested: (item, dither, components) => Store.retryInstall(item, dither, components)
        onSettingsRequested: item => Store.openSettings(item)
        onRemoveRequested: item => Store.remove(item)
        onCancelRequested: Store.cancel()
    }
}
