import QtQuick

// Game streaming library: the focused game's art fills the screen (Main
// draws `backdrop`), its name big on the picture, one row of box art below.
// Y opens the Hosts sheet (wake, main host, remove, pair); a host that
// sleeps shows Wake / Choose host instead of the row.
FocusScope {
    id: root
    property string debugView
    signal closeRequested()

    property string page: "library" // library | hosts | pair | address | quit
    property int pendingApp: -1
    property string pendingName
    property string hostsFocus: ""  // "add": land on Add by address

    readonly property var cur: Moonlight.current
    readonly property bool hasHost: !!cur.uuid
    readonly property var runningApp: Moonlight.apps.find(a => a.running) || null
    readonly property bool showGrid: hasHost && cur.state === "online" && Moonlight.apps.length > 0
    readonly property var focusedApp: showGrid ? appAt(row.currentIndex) : null
    // Scraped description and wide art (behavior.scraper); re-read when lookups finish.
    readonly property var focusedInfo: focusedApp ? (Info.revision, Info.info("stream", focusedApp.name)) : ({})
    // The last game played on this host stays behind the "asleep" / "offline" states.
    readonly property var recent: Prefs.recent[(Cfg.apps.find(a => a.type === "moonlight") || {}).id] || null
    readonly property string backdrop: focusedInfo.hero ? focusedInfo.hero
                                     : focusedApp && focusedApp.art ? focusedApp.art
                                     : recent && recent.host === cur.uuid ? recent.art || "" : ""
    readonly property string st: !hasHost ? "none"
                               : cur.state === "online" ? (Moonlight.loadingApps ? "loading" : Moonlight.apps.length ? "ok" : "empty")
                               : cur.state
    // The sheet pages darken the picture more, as dialogs do.
    readonly property real scrim: page === "library" ? (showGrid ? Theme.layout.backdrop.scrim : 0.72)
                                : page === "pair" ? 0.8 : Theme.layout.scrim.overlay

    // Games arriving after the library opened: go to them (focus was parked on the header).
    onShowGridChanged: if (showGrid && page === "library" && !row.activeFocus) Qt.callLater(focusDefault)
    function focusDefault() {
        if (page === "library") {
            if (showGrid) row.forceActiveFocus()
            else if (statusPrimary.visible) statusPrimary.forceActiveFocus()
            else header.titleItem.forceActiveFocus()
        } else if (page === "hosts") {
            const rows = hostRows()
            const want = hostsFocus === "add" ? addRow
                       : debugView === "moonlight-hosts" ? rows[1] // as in the design
                       : rows.find(r => r.host && r.host.uuid === cur.uuid)
            hostsFocus = ""
            ;(want || rows[0]).focusFirst()
        } else if (page === "pair") {
            pairing.focusDefault()
        } else if (page === "address") {
            entry.focusDefault()
        } else if (page === "quit") {
            quitStart.forceActiveFocus()
        }
    }
    function go(p) {
        page = p
        Qt.callLater(focusDefault)
    }
    function close() {
        Moonlight.close()
        closeRequested()
    }
    function back() {
        if (page === "library") close()
        else if (page === "pair") { Moonlight.cancelPair(); go("hosts") }
        else if (page === "quit") go("library")
        else if (page === "address") go("hosts")
        else go("library")
    }
    function play(app) {
        const r = Moonlight.play(app.id)
        if (r === "quit") {
            pendingApp = app.id
            pendingName = app.name
            go("quit")
        }
    }
    function startPair(address) {
        const err = Moonlight.pair(address)
        if (err !== "") {
            entry.error = err
            return false
        }
        go("pair")
        return true
    }
    function hostRows() {
        const out = []
        for (let i = 0; i < pairedRepeater.count; ++i) out.push(pairedRepeater.itemAt(i))
        for (let i = 0; i < foundRepeater.count; ++i) out.push(foundRepeater.itemAt(i))
        out.push(addRow)
        return out.filter(r => !!r)
    }
    function moveRow(item, d) {
        const rows = hostRows()
        const i = rows.indexOf(item) + d
        if (i >= 0 && i < rows.length) {
            rows[i].focusFirst()
            Qt.callLater(ensureVisible, rows[i])
        } else if (i < 0) {
            hostsSheet.backItem.forceActiveFocus()
        }
    }
    function ensureVisible(item) {
        if (!item || hostList.height <= 0)
            return
        const y = item.mapToItem(hostColumn, 0, 0).y
        let target = hostList.contentY
        if (y < target) target = y
        else if (y + item.height > target + hostList.height) target = y + item.height - hostList.height
        hostList.contentY = Math.max(0, Math.min(target, hostList.contentHeight - hostList.height))
    }

    // Pause polling while a stream runs; resume when back.
    readonly property bool live: Life.state === "launcher"
    onLiveChanged: live ? Moonlight.open() : Moonlight.close()
    Component.onCompleted: {
        Moonlight.open()
        syncApps()
        if (debugView === "moonlight-hosts") page = "hosts"
        else if (debugView === "moonlight-pair") page = "pair"
    }
    Connections {
        target: Moonlight
        function onPairingChanged() {
            if (Moonlight.pairing.state === "done" && root.page === "pair")
                pairDone.start()
        }
        function onAppsChanged() { root.syncApps(); Qt.callLater(root.refocusLibrary) }
        function onHostsChanged() { Qt.callLater(root.refocusLibrary) }
    }
    // Box art and "running" arrive while browsing: update cards in place so
    // the focused card stays where it is.
    ListModel { id: appModel }
    function syncApps() {
        const apps = Moonlight.apps
        let same = apps.length === appModel.count
        for (let i = 0; same && i < apps.length; ++i)
            same = appModel.get(i).appId === apps[i].id
        if (same) {
            for (let i = 0; i < apps.length; ++i)
                appModel.set(i, { appId: apps[i].id, name: apps[i].name, art: apps[i].art, running: apps[i].running })
            return
        }
        const keep = row.currentIndex >= 0 && row.currentIndex < appModel.count ? appModel.get(row.currentIndex).appId : -1
        appModel.clear()
        for (const a of apps) {
            appModel.append({ appId: a.id, name: a.name, art: a.art, running: a.running })
            Info.info("stream", a.name) // look them all up ahead of browsing
        }
        let i = apps.findIndex(a => a.id === keep)
        if (i < 0) {
            const recent = Prefs.recent[Cfg.apps.find(a => a.type === "moonlight").id]
            i = recent && recent.host === cur.uuid ? apps.findIndex(a => a.id === recent.gameId) : -1
        }
        if (i < 0) i = root.debugView === "moonlight" ? 3 : Math.max(0, apps.findIndex(a => a.running))
        row.currentIndex = Math.min(i, apps.length - 1)
    }
    function appAt(i) {
        if (i < 0 || i >= appModel.count)
            return null
        const id = appModel.get(i).appId
        return Moonlight.apps.find(a => a.id === id) || null
    }
    // Focus left on something that just disappeared (e.g. Wake once waking).
    function refocusLibrary() {
        if (page !== "library" || !root.activeFocus)
            return
        const onHeader = header.backItem.activeFocus || header.titleItem.activeFocus || addHost.activeFocus
        if ((row.activeFocus && !showGrid) || ((statusPrimary.activeFocus || statusHosts.activeFocus) && showGrid)
                || (!onHeader && !row.activeFocus && !statusPrimary.activeFocus && !statusHosts.activeFocus))
            focusDefault()
    }

    Timer {
        id: pairDone
        interval: 900
        onTriggered: { Moonlight.cancelPair(); root.go("library") }
    }
    MouseArea { anchors.fill: parent }

    // ------------------------------------------------------------ library
    FocusScope {
        id: library
        anchors.fill: parent
        visible: root.page === "library" || root.page === "hosts" || root.page === "quit"
        focus: root.page === "library"
        opacity: root.page === "library" ? 1 : 0.35

        LibraryHeader {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: Theme.safeY
            anchors.leftMargin: Theme.safeX
            anchors.rightMargin: Theme.safeX
            title: root.hasHost ? root.cur.name : "Game streaming"
            titleChevron: Moonlight.hosts.length > 1
            onBackRequested: root.close()
            onTitleActivated: Moonlight.hosts.length > 1 ? Moonlight.cycleHost() : root.go("hosts")
            onDownPressed: root.focusDefault()
            RoundButton {
                id: addHost
                onPicture: true
                iconName: "plus"
                label: "Add host"
                KeyNavigation.left: header.titleItem
                Keys.onDownPressed: root.focusDefault()
                onActivated: { root.hostsFocus = "add"; root.go("hosts") }
            }
        }

        // What A plays, or what is going on with the host.
        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Theme.safeX
            y: root.showGrid ? Theme.px(210) : Theme.px(300)
            spacing: Theme.px(22)
            Row {
                width: parent.width
                spacing: Theme.px(36)
                GameLogo {
                    id: logo
                    anchors.verticalCenter: parent.verticalCenter
                    source: root.showGrid ? (root.focusedInfo.logo || "") : ""
                }
                Label {
                    role: "hero"
                    font.pixelSize: Theme.px(root.showGrid ? 112 : 104)
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - (logo.visible ? logo.width + parent.spacing : 0)
                    maximumLineCount: 1
                    text: {
                        const n = root.cur.name
                        switch (root.st) {
                        case "ok": return root.focusedApp ? root.focusedApp.name : ""
                        case "none": return "No host yet"
                        case "checking": return "Connecting…"
                        case "loading": return "Loading games…"
                        case "empty": return "No games on " + n
                        case "waking": return "Waking " + n + "…"
                        default: return root.cur.canWake ? n + " is asleep" : n + " is offline"
                        }
                    }
                }
            }
            Label {
                visible: root.showGrid && text !== ""
                role: "body"
                font.pixelSize: Theme.px(28)
                width: Math.min(Theme.px(1000), parent.width)
                wrapMode: Text.WordWrap
                maximumLineCount: 3
                lineHeight: 1.2
                text: root.focusedInfo.description || ""
            }
            Label {
                role: "body"
                font.pixelSize: Theme.px(28)
                visible: text !== ""
                width: Math.min(Theme.px(1300), parent.width)
                wrapMode: Text.WordWrap
                text: root.st === "none" ? "Pair a PC running Sunshine or GeForce Experience to stream its games."
                    : root.st === "offline" && !root.cur.canWake ? "Turn it on, then it shows up here."
                    : root.st === "waking" ? "This can take a minute."
                    : ""
            }
            IndeterminateBar {
                visible: root.st === "checking" || root.st === "loading" || root.st === "waking"
            }
            Row {
                visible: !root.showGrid
                topPadding: Theme.px(16)
                spacing: Theme.px(16)
                FlatButton {
                    id: statusPrimary
                    visible: root.st === "none" || (root.st === "offline" && !!root.cur.canWake)
                    text: root.st === "none" ? "Add host" : "Wake"
                    iconName: root.st === "none" ? "plus" : "power"
                    KeyNavigation.right: statusHosts
                    Keys.onUpPressed: header.titleItem.forceActiveFocus()
                    onActivated: root.st === "none" ? (root.hostsFocus = "add", root.go("hosts"))
                                                    : Moonlight.wake(root.cur.uuid)
                }
                FlatButton {
                    id: statusHosts
                    visible: root.hasHost && root.st !== "ok"
                    text: "Choose host"
                    onPicture: true
                    KeyNavigation.left: statusPrimary.visible ? statusPrimary : null
                    Keys.onUpPressed: header.titleItem.forceActiveFocus()
                    onActivated: root.go("hosts")
                }
            }
        }

        GameRow {
            id: row
            visible: root.showGrid
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.px(40)
            model: appModel
            onUpPressed: header.titleItem.forceActiveFocus()
            onPlayed: (i) => { const a = root.appAt(i); if (a) root.play(a) }
        }

        HintBar {
            visible: !root.showGrid
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: Theme.safeX
            anchors.bottomMargin: Theme.safeY
            hints: [{ a: "select", t: "Select" }, { a: "alt", t: "Hosts" }, { a: "back", t: "Back" }]
        }
        Label {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: Theme.safeX
            anchors.bottomMargin: Theme.safeY
            role: "body"
            color: Theme.danger
            text: Moonlight.message
        }
    }

    // ------------------------------------------------------------ hosts
    Sheet {
        id: hostsSheet
        visible: root.page === "hosts"
        focus: visible
        title: "Hosts"
        onBackRequested: root.go("library")
        actions: FlatButton {
            id: addHostButton
            compact: true
            iconName: "plus"
            text: "Add"
            KeyNavigation.left: hostsSheet.backItem
            Keys.onDownPressed: root.hostRows()[0].focusFirst()
            onActivated: root.go("address")
        }

        Flickable {
            id: hostList
            anchors.fill: parent
            contentHeight: hostColumn.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: hostColumn
                width: parent.width
                spacing: Theme.px(12)
                Label {
                    role: "body"
                    font.pixelSize: Theme.px(22)
                    color: Theme.muted
                    text: "Paired"
                }
                Repeater {
                    id: pairedRepeater
                    model: Moonlight.hosts
                    HostRow {
                        id: pairedRow
                        required property var modelData
                        kind: "paired"
                        host: modelData
                        onUpPressed: root.moveRow(pairedRow, -1)
                        onDownPressed: root.moveRow(pairedRow, 1)
                        onOpenRequested: (uuid) => { Moonlight.selectHost(uuid); root.go("library") }
                    }
                }
                Label {
                    visible: Moonlight.hosts.length === 0
                    role: "body"
                    color: Theme.faint
                    text: "None yet"
                }
                Item { width: 1; height: Theme.px(8) }
                Row {
                    spacing: Theme.px(16)
                    Label {
                        role: "body"
                        font.pixelSize: Theme.px(22)
                        color: Theme.muted
                        text: "Found on network"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    IndeterminateBar {
                        width: Theme.px(160)
                        visible: hostsSheet.visible && Cfg.moonlight.discovery
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                Repeater {
                    id: foundRepeater
                    model: Moonlight.found
                    HostRow {
                        id: foundRow
                        required property var modelData
                        kind: "found"
                        host: modelData
                        onUpPressed: root.moveRow(foundRow, -1)
                        onDownPressed: root.moveRow(foundRow, 1)
                        onPairRequested: (address) => root.startPair(address)
                    }
                }
                HostRow {
                    id: addRow
                    kind: "add"
                    onUpPressed: root.moveRow(addRow, -1)
                    onDownPressed: root.moveRow(addRow, 1)
                    onAddRequested: root.go("address")
                }
            }
        }
    }

    // ------------------------------------------------------------ quit running app?
    Sheet {
        visible: root.page === "quit"
        focus: visible
        title: "Quit " + (root.runningApp ? root.runningApp.name : "the running game") + "?"
        onBackRequested: root.go("library")
        Column {
            width: parent.width
            spacing: Theme.px(24)
            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                role: "body"
                font.pixelSize: Theme.px(28)
                text: (root.runningApp ? root.runningApp.name : "Another game") + " is running on " + (root.cur.name || "the host")
                      + ". Starting " + root.pendingName + " quits it; unsaved progress may be lost."
            }
            Row {
                spacing: Theme.px(16)
                FlatButton {
                    id: quitStart
                    text: "Quit and start"
                    iconName: "play"
                    onActivated: { Moonlight.quitAndPlay(root.pendingApp); root.go("library") }
                    KeyNavigation.right: quitCancel
                }
                FlatButton {
                    id: quitCancel
                    text: "Cancel"
                    onActivated: root.go("library")
                    KeyNavigation.left: quitStart
                }
            }
        }
    }

    StreamPairing {
        id: pairing
        anchors.fill: parent
        visible: root.page === "pair"
        onCancelled: { Moonlight.cancelPair(); root.go("hosts") }
        onRetry: { const a = Moonlight.pairing.address; root.startPair(a) }
    }

    TextEntry {
        id: entry
        anchors.fill: parent
        visible: root.page === "address"
        enabled: visible
        title: "Add host"
        iconName: "monitor"
        submitText: "Pair"
        address: true
        hint: "IP address or name of the PC, e.g. 192.168.1.20"
        onSubmitted: (text) => root.startPair(text)
        onCancelled: root.go("hosts")
        onVisibleChanged: if (visible) { text = ""; error = ""; mode = "lower"; row = 0; col = 0 }
    }

    Keys.onPressed: (event) => {
        if (Theme.isAlt(event.key) && (root.page === "library" || root.page === "hosts")) {
            event.accepted = true
            root.go(root.page === "hosts" ? "library" : "hosts")
            return
        }
        if (!Theme.isBack(event.key) || root.page === "address")
            return
        event.accepted = true
        root.back()
    }
}
