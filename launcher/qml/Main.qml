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

    // "" (home), "search", "bluetooth", "network", "sound", "moonlight", "library" or "files"
    property string panel: ""
    // The Cfg.apps entry whose game library is open (panel "library")
    property var libraryApp: null
    // Home tile to focus when a panel opened from a tile closes (-1: last launched)
    property int returnIndex: -1
    // Notifications / volume drawn inside this window (windowed, screenshots)
    // instead of on their own click-through surface.
    property bool inlineIndicators: true
    property alias indicatorWindow: indicatorWindow
    property alias cursorShield: cursorShield
    // Where the pointer rests and whether its cursor shows (C++ reads these
    // for the cursor shield when an app comes to the front).
    readonly property bool pointerShown: Theme.pointerActive
    readonly property real pointerX: Theme.pointerX
    readonly property real pointerY: Theme.pointerY
    readonly property bool fakeApp: debugView === "notifications" || debugView === "volume"
                                    || (overlayMode && debugView.startsWith("overlay"))
    property string debugView: ""
    // X on a suspended game: {id, title} while its "Close …?" sheet is up.
    property var closeAsk: null
    // "Ember Coast is still running. It closes first."
    function closesText(closes) {
        const names = (closes || []).map(c => c.remote && c.hostName ? c.title + " on " + c.hostName : c.title)
        if (names.length === 0)
            return ""
        const list = names.length === 1 ? names[0]
                   : names.slice(0, -1).join(", ") + " and " + names[names.length - 1]
        return list + (names.length === 1 ? " is still running. It closes first." : " are still running. They close first.")
    }
    // "Other hosts" from the in-app menu: the Hosts sheet once back home.
    property bool pendingHosts: false
    readonly property bool overlayMode: Overlay.open && Life.state === "running"
    // Sleep over a running app: only the sleep screen, the app right under it.
    readonly property bool asleepOverApp: Idle.idle && Life.state === "running"

    // AirPlay: a phone that starts playing comes to the front by itself (home,
    // a menu or the sleep screen make way); over another app it asks first.
    // Music has no window of its own: the launcher shows what plays.
    readonly property bool airplayFront: Life.state === "running" && Life.appId === "airplay"
    readonly property bool airplayScreen: airplayFront && !Life.appOnScreen && !asleepOverApp
    property bool airplayDeclined: false // "Not now" for this phone, until it disconnects
    property bool airplayAsked: false
    function airplayCheck() {
        if (!AirPlay.enabled)
            return
        if (AirPlay.state === "idle") {
            airplayDeclined = false
            airplayAsked = false
            return
        }
        if (AirPlay.state === "pin") {
            // On home the PIN fills the screen; over an app it shows in the menu.
            if (Life.state === "running" && !airplayFront && !overlayMode) {
                window.overlayPage = "airplay"
                Overlay.show()
            }
            return
        }
        if (airplayDeclined || airplayFront)
            return
        if (Life.isSuspended("airplay")) {
            // Suspended music, and now the phone mirrors: that is meant for the TV.
            if (Life.state === "launcher" && AirPlay.mode !== "audio" && airplayLastMode === "audio")
                Life.resume("airplay")
            return
        }
        if (Life.state === "launcher") {
            panel = ""
            Life.launch("airplay")
        } else if (Life.state === "running" && !airplayAsked) {
            airplayAsked = true
            if (overlayMode && overlayLoader.item)
                overlayLoader.item.open("airplay")
            else {
                window.overlayPage = "airplay"
                Overlay.show()
            }
        }
    }
    property string airplayLastMode: ""
    Connections {
        target: AirPlay
        function onChanged() {
            if (AirPlay.state !== "idle" && !window.airplayFront)
                Idle.activity() // wake for the phone (PIN, or it starts playing)
            window.airplayCheck()
            window.airplayLastMode = AirPlay.mode
        }
    }
    onAirplayScreenChanged: if (airplayScreen && !overlayMode) Qt.callLater(() => airplayNowPlaying.forceActiveFocus())
    // Back from the in-app menu over AirPlay music: Now Playing takes the keys again.
    onOverlayModeChanged: if (!overlayMode && airplayScreen) Qt.callLater(() => airplayNowPlaying.forceActiveFocus())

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
        else if (a.type === "library" || a.type === "files")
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
        openPanel(libraryApp.type === "files" ? "files" : "library")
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
        if (launchAsk.visible || closeAskSheet.visible)
            return // the question keeps focus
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
        else if (debugView.startsWith("files"))
            openLibrary(Cfg.apps.findIndex(a => a.type === "files"))
    }

    FocusScope {
        id: rootScope
        anchors.fill: parent
        focus: true

        // Opaque under everything, except over an app's own window (menu,
        // sleep). AirPlay music has none on screen: a frame UxPlay left
        // behind must not show through while the sleep screen fades in.
        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            visible: !((window.overlayMode || window.asleepOverApp) && Life.appOnScreen)
        }

        // The picture behind home, its menus and the libraries (never over a
        // running app): the focused item's artwork, or the configured background.
        Backdrop {
            id: backdrop
            anchors.fill: parent
            visible: !window.overlayMode && !window.fakeApp && !window.asleepOverApp
            playing: Life.state === "launcher" && !Idle.idle
            readonly property bool library: window.panel === "moonlight" || window.panel === "library" || window.panel === "files"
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
            visible: window.panel === "" && !window.overlayMode && !window.asleepOverApp
            opacity: visible ? 1 : 0
            onOpenBluetooth: window.openBluetooth()
            onOpenNetwork: window.openNetwork()
            onOpenSound: window.openSound()
            onOpenMoonlight: (index) => window.openMoonlight(index)
            onOpenLibrary: (index) => window.openLibrary(index)
            onSearchRequested: (text) => window.openSearch(text)
            onCloseConfirmRequested: (id, title) => { window.closeAsk = { id: id, title: title } }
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
                           : window.panel === "library" ? libraryComponent
                           : window.panel === "files" ? filesComponent : netComponent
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
            id: filesComponent
            FilesView {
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

        // Starting this closes that (one game at a time, or room for another
        // suspended app), and X on a suspended game's card.
        ConfirmSheet {
            id: launchAsk
            readonly property var p: Life.pendingLaunch
            visible: Cfg.valid && Life.state === "launcher" && p.id !== undefined
            title: visible ? "Start " + p.label + "?" : ""
            text: visible ? window.closesText(p.closes) : ""
            confirmText: visible ? "Start " + p.label : ""
            onConfirmed: Life.confirmLaunch()
            onCancelled: Life.cancelLaunch()
            onVisibleChanged: visible ? Qt.callLater(() => { forceActiveFocus(); focusDefault() })
                                      : Qt.callLater(window.restoreFocus)
        }
        ConfirmSheet {
            id: closeAskSheet
            readonly property var entry: window.closeAsk ? home.suspendedFor(window.closeAsk.id) : null
            visible: Cfg.valid && Life.state === "launcher" && entry !== null && !launchAsk.visible
            title: visible ? "Close " + window.closeAsk.title + "?" : ""
            text: !visible ? "" : entry.remote
                  ? window.closeAsk.title + " quits on " + (entry.session.hostName || "the host") + "."
                  : window.closeAsk.title + " closes. Progress you have not saved is lost."
            confirmText: "Close"
            confirmIcon: "power"
            danger: true
            onConfirmed: { const id = window.closeAsk.id; window.closeAsk = null; Life.closeSuspended(id) }
            onCancelled: window.closeAsk = null
            onVisibleChanged: visible ? Qt.callLater(() => { forceActiveFocus(); focusDefault() })
                                      : Qt.callLater(window.restoreFocus)
        }

        TransitionView {
            anchors.fill: parent
            visible: opacity > 0 && !window.overlayMode && !window.fakeApp && !window.asleepOverApp
            shown: (Life.state === "launching" || Life.state === "closing" || Life.state === "running")
                   && !window.airplayScreen
        }

        AirPlayNowPlaying {
            id: airplayNowPlaying
            anchors.fill: parent
            // Stays under the menu and the sleep screen (it is the "app" there),
            // so nothing behind it shows while they fade in.
            shown: window.airplayFront && !Life.appOnScreen
        }

        AirPlayPin {
            anchors.fill: parent
            shown: AirPlay.state === "pin" && Life.state === "launcher" && Cfg.valid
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
            source: visible ? "image://icon/background/lake" : ""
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
                item.airplayAccepted.connect(() => {
                    Overlay.close()
                    if (Life.canSuspend)
                        Life.suspend()
                    else
                        Life.home()
                })
                item.airplayDeclined.connect(() => {
                    Overlay.close()
                    window.airplayDeclined = true
                    AirPlay.disconnect()
                })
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
            Qt.callLater(window.airplayCheck)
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

    // A tiny invisible surface right under a hidden pointer while an app comes
    // to the front: the compositor shows its blank cursor instead of the
    // app's, until the mouse really moves off it (set up in C++).
    Window {
        id: cursorShield
        visible: false
        color: "transparent"
        width: 16
        height: 16
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.BlankCursor
            onExited: cursorShield.visible = false
            onPressed: cursorShield.visible = false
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
