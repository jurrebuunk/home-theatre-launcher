import QtQuick

Window {
    id: window
    width: 1920
    height: 1080
    visible: false
    // Always transparent: the surface keeps its alpha (switching an opaque
    // Wayland surface to transparent later leaves it opaque on labwc), and
    // the background below is drawn by an item instead.
    color: "transparent"
    title: "Home Theatre"

    // "" (home), "search", "bluetooth", "network", "sound", "moonlight" or "library"
    property string panel: ""
    // The Cfg.apps entry whose game library is open (panel "library")
    property var libraryApp: null
    // Home tile to focus when a panel opened from a tile closes (-1: last launched)
    property int returnIndex: -1
    // Notifications / volume drawn inside this window (windowed, screenshots)
    // instead of on their own click-through surface.
    property bool inlineIndicators: true
    property alias indicatorWindow: indicatorWindow
    readonly property bool fakeApp: debugView === "notifications" || debugView === "volume"
                                    || (overlayMode && debugView.startsWith("overlay"))
    property string debugView: ""
    // "Other hosts" from the in-app menu: the Hosts sheet once back home.
    property bool pendingHosts: false
    readonly property bool overlayMode: Overlay.open && Life.state === "running"

    onHeightChanged: Theme.screenHeight = height
    Component.onCompleted: {
        Theme.screenHeight = height
        Qt.callLater(restoreFocus)
    }

    function openPanel(name) {
        if (Life.state !== "launcher" || !Cfg.valid)
            return
        panelOut.stop()
        panelLoader.fade = 1
        panel = name
    }
    function openBluetooth() { openPanel("bluetooth") }
    function openNetwork() { openPanel("network") }
    function openSound() { openPanel("sound") }
    function openMoonlight(index) {
        const i = Cfg.apps.findIndex(a => a.type === "moonlight")
        if (i < 0)
            return
        returnIndex = index >= 0 ? index : i
        openPanel("moonlight")
    }
    // Search: what was typed on a physical keyboard to start with.
    property string searchText: ""
    function openSearch(text) {
        searchText = text || ""
        openPanel("search")
    }
    // An app picked in search: its library, or launch it (home underneath,
    // with its tile focused once it is back).
    function openApp(index) {
        const a = Cfg.apps[index]
        if (!a)
            return
        returnIndex = index
        if (a.type === "moonlight")
            openMoonlight(index)
        else if (a.type === "library")
            openLibrary(index)
        else {
            panel = ""
            Life.launch(a.id)
            Qt.callLater(restoreFocus)
        }
    }
    function openMoonlightLibrary() { openMoonlight(-1) } // control API
    function openLibrary(index) {
        if (index < 0 || index >= Cfg.apps.length)
            return
        libraryApp = Cfg.apps[index]
        returnIndex = index
        openPanel("library")
    }
    // Menus shrink back into the right edge and fade (libraries just fade).
    function closePanel() {
        if (panel === "" || panelOut.running)
            return
        panelOut.start()
    }
    NumberAnimation {
        id: panelOut
        target: panelLoader; property: "fade"; from: 1; to: 0
        duration: Math.round(Theme.sheetMs * 0.7); easing.type: Easing.InCubic
        onFinished: {
            window.panel = ""
            panelLoader.fade = 1
            Qt.callLater(window.restoreFocus)
        }
    }
    function restoreFocus() {
        if (overlayMode)
            return
        if (Life.state === "error")
            return // ErrorView focuses itself
        if (panel !== "")
            panelLoader.item && panelLoader.item.focusDefault()
        else {
            home.focusTile(returnIndex >= 0 ? returnIndex : Life.lastIndex)
            returnIndex = -1
        }
    }

    onDebugViewChanged: {
        if (debugView === "bluetooth" || debugView === "bt-no-adapter") // "pairing": the request pops it up
            panel = "bluetooth"
        else if (debugView.startsWith("network"))
            panel = "network"
        else if (debugView === "sound")
            panel = "sound"
        else if (debugView.startsWith("home-")) {
            returnIndex = parseInt(debugView.substring(5))
            Qt.callLater(restoreFocus)
        } else if (debugView.startsWith("search"))
            openSearch(debugView.replace(/^search-?/, ""))
        else if (debugView.startsWith("moonlight"))
            panel = "moonlight"
        else if (debugView === "library")
            openLibrary(Cfg.apps.findIndex(a => a.type === "library"))
    }

    FocusScope {
        id: rootScope
        anchors.fill: parent
        focus: true

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            visible: !window.overlayMode
        }

        // The picture behind home, its menus and the libraries (never over a
        // running app): the focused item's artwork, or the configured background.
        Backdrop {
            id: backdrop
            anchors.fill: parent
            visible: !window.overlayMode && !window.fakeApp
            playing: Life.state === "launcher" && !Idle.idle
            readonly property bool library: window.panel === "moonlight" || window.panel === "library"
            readonly property Item view: library && panelLoader.item ? panelLoader.item : null
            source: Theme.layout.backdrop.follow === "fixed" ? ""
                  : view ? view.backdrop : home.backdrop
            scrim: view ? view.scrim
                 : window.panel !== "" ? Theme.layout.scrim.overlay
                 : Theme.layout.backdrop.scrim
        }

        HomeView {
            id: home
            anchors.fill: parent
            focus: true
            visible: window.panel === "" && !window.overlayMode
            opacity: visible ? 1 : 0
            onOpenBluetooth: window.openBluetooth()
            onOpenNetwork: window.openNetwork()
            onOpenSound: window.openSound()
            onOpenMoonlight: (index) => window.openMoonlight(index)
            onOpenLibrary: (index) => window.openLibrary(index)
            onSearchRequested: (text) => window.openSearch(text)
        }

        Loader {
            id: panelLoader
            anchors.fill: parent
            active: window.panel !== ""
            visible: !window.overlayMode
            property real fade: 1
            readonly property bool sheet: window.panel === "bluetooth" || window.panel === "sound" || window.panel === "network"
                                          || window.panel === "search"
            opacity: fade
            transform: Scale {
                origin.x: panelLoader.width - Theme.sheetInset
                origin.y: panelLoader.height / 2
                xScale: panelLoader.sheet ? 0.94 + 0.06 * panelLoader.fade : 1
                yScale: panelLoader.sheet ? 0.94 + 0.06 * panelLoader.fade : 1
            }
            sourceComponent: window.panel === "search" ? searchComponent
                           : window.panel === "bluetooth" ? btComponent
                           : window.panel === "sound" ? soundComponent
                           : window.panel === "moonlight" ? moonlightComponent
                           : window.panel === "library" ? libraryComponent : netComponent
            onLoaded: Qt.callLater(() => { item.forceActiveFocus(); item.focusDefault() })
        }
        Component {
            id: searchComponent
            SearchView {
                initialText: window.searchText
                onCloseRequested: window.closePanel()
                onOpenApp: (index) => window.openApp(index)
            }
        }
        Component {
            id: btComponent
            BluetoothView {
                forceNoAdapter: window.debugView === "bt-no-adapter"
                onCloseRequested: window.closePanel()
            }
        }
        Component {
            id: soundComponent
            SoundView {
                onCloseRequested: window.closePanel()
            }
        }
        Component {
            id: moonlightComponent
            MoonlightView {
                debugView: window.debugView
                onCloseRequested: window.closePanel()
            }
        }
        Component {
            id: libraryComponent
            LibraryView {
                app: window.libraryApp
                debugView: window.debugView
                onCloseRequested: window.closePanel()
            }
        }
        Component {
            id: netComponent
            NetworkView {
                debugView: window.debugView
                onCloseRequested: window.closePanel()
            }
        }

        TransitionView {
            anchors.fill: parent
            visible: opacity > 0 && !window.overlayMode && !window.fakeApp
            shown: Life.state === "launching" || Life.state === "closing" || Life.state === "running"
        }

        ErrorView {
            id: errorView
            anchors.fill: parent
            shown: Life.state === "error"
        }

        IdleView {
            anchors.fill: parent
        }

        // Screenshots only: a stand-in for the running app behind the menu.
        Image {
            anchors.fill: parent
            visible: window.fakeApp
            source: visible ? "image://icon/background/mountains" : ""
            sourceSize: Qt.size(width, height)
        }
        Loader {
            id: overlayLoader
            anchors.fill: parent
            active: window.overlayMode
            sourceComponent: OverlayView {}
            onLoaded: {
                item.forceActiveFocus()
                item.showHostsRequested.connect(() => { window.pendingHosts = true; Life.home() })
                const sub = window.debugView.replace(/^overlay-?/, "").replace(/^(stream|wii)-?/, "")
                                            .replace(/^stop$/, "close").replace(/^settings$/, "stream")
                item.open(window.overlayPage !== "" ? window.overlayPage : sub === "" ? "main" : sub)
                window.overlayPage = ""
            }
        }

        Indicators {
            anchors.fill: parent
            visible: window.inlineIndicators
        }

        FatalConfigView {
            anchors.fill: parent
            visible: !Cfg.valid
        }

        // Mouse: note real pointer moves (Theme.pointerMoved) and hide the
        // cursor after appearance.cursor.hideAfter seconds without one, so
        // it is not in the way when the remote or a controller is used.
        HoverHandler {
            id: pointer
            property point last: Qt.point(-1, -1)
            onHoveredChanged: Theme.pointerInside = hovered
            onPointChanged: {
                const p = point.scenePosition
                if (Math.abs(p.x - last.x) < 1 && Math.abs(p.y - last.y) < 1)
                    return // content moved under a resting pointer
                const first = last.x < 0
                last = p
                Theme.pointerX = p.x
                Theme.pointerY = p.y
                if (first)
                    return // where the pointer already was (window shown), not a move
                Theme.lastPointerMove = Date.now()
                Theme.pointerActive = true
                cursorTimer.restart()
            }
        }
        Timer {
            id: cursorTimer
            interval: Math.max(1, Theme.layout.cursor ? Theme.layout.cursor.hideAfter : 3) * 1000
            onTriggered: Theme.pointerHold ? restart() : (Theme.pointerActive = false)
        }
        // Over everything while hidden; lets clicks through.
        MouseArea {
            anchors.fill: parent
            z: 10000
            visible: !Theme.pointerActive
            acceptedButtons: Qt.NoButton
            cursorShape: Qt.BlankCursor
        }
    }

    // A device asking to pair or connect: show the prompt right away, with
    // its choice focused (the Bluetooth sheet, or that page of the in-app
    // menu over a running app), and close it again once it is answered.
    property bool pairingPopup: false
    property string overlayPage: ""
    readonly property bool btAsking: Object.keys(Bt.request).length > 0 || Object.keys(Bt.pairing).length > 0
    Connections {
        target: Bt
        function onRequestChanged() {
            if (Object.keys(Bt.request).length === 0)
                return
            if (Life.state === "launcher" && Cfg.valid) {
                if (window.panel === "bluetooth")
                    return // already on screen
                window.pairingPopup = true
                window.openPanel("bluetooth")
            } else if (Life.state === "running") {
                if (window.overlayMode) {
                    if (!overlayLoader.item || overlayLoader.item.page === "bluetooth")
                        return // already on screen
                    overlayLoader.item.open("bluetooth")
                } else {
                    window.overlayPage = "bluetooth"
                    Overlay.show()
                }
                window.pairingPopup = true
            }
        }
    }
    onBtAskingChanged: {
        if (btAsking || !pairingPopup)
            return
        pairingPopup = false
        if (overlayMode)
            Overlay.close()
        else if (panel === "bluetooth")
            closePanel()
    }

    // The in-app menu button on home: the focused card's second action.
    Connections {
        target: Overlay
        function onLauncherMenu() {
            if (window.panel === "" && Life.state === "launcher")
                home.resume(home.current)
        }
    }

    Connections {
        target: Life
        function onChanged() {
            if (Life.state !== "launcher")
                return
            if (window.pendingHosts) {
                window.pendingHosts = false
                window.openMoonlight(-1)
                Qt.callLater(() => { if (panelLoader.item && panelLoader.item.go) panelLoader.item.go("hosts") })
                return
            }
            Qt.callLater(window.restoreFocus)
        }
        function onHomeAtLauncher() {
            if (window.panel !== "") {
                if (panelLoader.item)
                    panelLoader.item.close()
                else
                    window.closePanel()
            }
        }
    }

    // Click-through layer-shell surface above everything (set up in C++).
    Window {
        id: indicatorWindow
        visible: false
        color: "transparent"
        width: window.width
        height: window.height
        Indicators {
            anchors.fill: parent
            visible: !window.inlineIndicators
        }
    }
}
