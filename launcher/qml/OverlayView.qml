import QtQuick

// In-app menu over a running app: the app keeps running behind one dim
// layer; a sheet on the right shows what is playing, the session actions
// (Keep playing — Continue for an app that is not a game —, Suspend when the
// app may keep running behind home, and Close) and a grid of quick settings
// that open their menus.
FocusScope {
    id: root
    // main | close | controllers | players | sound | network | bluetooth | stream | host | saves
    property string page: "main"
    property string savesMode: "save"
    // The tile (or session action) a menu was opened from: focus goes back to it.
    property string returnTo: ""
    property int runtime: 0      // minutes the app has been running
    readonly property bool stream: !!Life.session.host
    // A game (stream or library) is "played"; anything else is an application.
    readonly property bool game: stream || app.type === "library"
    readonly property bool airplay: Life.appId === "airplay"
    readonly property string resumeText: game ? "Keep playing"
                                       : airplay && AirPlay.mode !== "audio" ? "Keep watching" : "Continue"
    readonly property string stopText: "Close"
    readonly property var app: Cfg.apps.find(a => a.id === Life.appId) || ({})
    readonly property bool hasSaves: (app.saveSlots || 0) > 0
    readonly property bool hasPlayers: (app.players || 0) > 0
    signal showHostsRequested()

    // The main sheet grows out of the right edge like the menu sheets; closing
    // (B, Keep playing, a click outside) plays it backwards with the dim layer.
    property real shown: 0
    property real dimShown: 0
    function popInMain() {
        dismissAnim.stop()
        shown = 0
        mainIn.restart()
    }
    function dismiss() {
        if (dismissAnim.running)
            return
        mainIn.stop()
        dismissAnim.start()
    }
    NumberAnimation {
        id: mainIn
        target: root; property: "shown"; to: 1
        duration: Theme.sheetMs; easing.type: Easing.OutCubic
    }
    NumberAnimation on dimShown { from: 0; to: 1; duration: Theme.sheetMs; easing.type: Easing.OutCubic }
    ParallelAnimation {
        id: dismissAnim
        NumberAnimation { target: root; property: "shown"; to: 0; duration: Math.round(Theme.sheetMs * 0.7); easing.type: Easing.InCubic }
        NumberAnimation { target: root; property: "dimShown"; to: 0; duration: Math.round(Theme.sheetMs * 0.7); easing.type: Easing.InCubic }
        NumberAnimation { target: subLoader; property: "opacity"; to: 0; duration: Math.round(Theme.sheetMs * 0.7); easing.type: Easing.InCubic }
        onFinished: Overlay.close()
    }

    function open(p) {
        returnTo = ""
        page = p || "main"
        updateRuntime()
        Qt.callLater(focusPage)
    }
    function focusPage() {
        if (page === "main") {
            const i = root.quick.findIndex(t => t.key === returnTo)
            const s = root.sessionActions.findIndex(a => a.key === returnTo)
            if (i >= 0 && tiles.itemAt(i))
                tiles.itemAt(i).forceActiveFocus()
            else if (s >= 0 && sessionRepeater.itemAt(s))
                sessionRepeater.itemAt(s).forceActiveFocus()
            else
                (sessionRepeater.itemAt(0) || tiles.itemAt(0)).forceActiveFocus()
        }
        else if (page === "close")
            confirmClose.forceActiveFocus()
        else if (page === "airplay")
            (AirPlay.state === "pin" ? airplayNotNow : airplayShow).forceActiveFocus()
        else if (subLoader.item) {
            subLoader.item.forceActiveFocus()
            subLoader.item.focusDefault()
        }
    }
    function go(p) {
        page = p
        Qt.callLater(focusPage)
    }
    function updateRuntime() {
        runtime = Life.runningSince > 0 ? Math.max(0, Math.floor((Date.now() - Life.runningSince) / 60000)) : 0
    }
    readonly property string runtimeText: Math.floor(runtime / 60) + ":" + String(runtime % 60).padStart(2, "0")
    readonly property string metaText: {
        const parts = [(app.label || "").toUpperCase()]
        if (stream && Life.session.hostName)
            parts.push(Life.session.hostName.toUpperCase())
        if (Life.runningSince > 0)
            parts.push(runtimeText)
        return parts.join(" · ")
    }

    Timer {
        interval: 15000
        repeat: true
        running: root.visible
        onTriggered: root.updateRuntime()
    }

    // One flat dim layer: the app stays visible and keeps running underneath.
    Rectangle {
        anchors.fill: parent
        color: Theme.scrim
        opacity: Overlay.dim * root.dimShown
    }
    MouseArea {
        anchors.fill: parent
        onClicked: root.dismiss()
    }

    // ---------------------------------------------------------------- main
    readonly property var sessionActions: {
        const a = [{ key: "play", label: resumeText, icon: "play" }]
        if (Life.canSuspend)
            a.push({ key: "suspend", label: "Suspend", icon: "pause" })
        a.push({ key: "stop", label: stopText, icon: "power", danger: true })
        return a
    }
    function act(key) {
        if (key === "play") root.dismiss()
        else if (key === "suspend") Life.suspend()
        else if (key === "stop") { returnTo = "stop"; go("close") }
    }
    readonly property var quick: {
        const t = []
        const players = Input.controllers.length
        if (hasPlayers)
            t.push({ key: "players", label: app.playersLabel || "Players", icon: "wii-remote",
                     value: Math.min(players, app.players) + "/" + app.players })
        else
            t.push({ key: "controllers", label: "Controllers", icon: "gamepad", value: String(players) })
        if (hasSaves) {
            const times = Saves.times
            let last = 0, lastSlot = 0
            for (let i = 0; i < times.length; ++i)
                if (times[i] > last) { last = times[i]; lastSlot = i + 1 }
            t.push({ key: "save", label: "Save state", icon: "save", value: "slot " + (lastSlot > 0 && lastSlot < Saves.slotCount ? lastSlot + 1 : 1) })
            t.push({ key: "load", label: "Load state", icon: "history",
                     value: last > 0 ? Qt.formatTime(new Date(last), "HH:mm") : "—" })
        }
        if (Cfg.sound.enable)
            t.push({ key: "sound", label: "Sound", icon: Sound.muted ? "volume-off" : "volume",
                     value: !Sound.available ? "" : Sound.muted ? "—" : String(Sound.volume) })
        t.push({ key: "network", label: "Network", icon: Theme.networkIcon(),
                 value: Nm.primaryKind === "wifi" ? "Wi-Fi" : Net.state === "online" ? (Net.interfaceName || "") : "offline",
                 warn: Net.state === "offline" })
        t.push({ key: "bluetooth", label: "Bluetooth", icon: Bt.hasAdapter ? "bluetooth" : "bluetooth-off",
                 value: Bt.connectedCount > 0 ? String(Bt.connectedCount) : "" })
        if (stream) {
            const s = Prefs.stream
            t.push({ key: "stream", label: "Stream", icon: "stats",
                     value: (s.resolution || "auto") + (s.fps ? s.fps : "") })
            t.push({ key: "host", label: "Host", icon: "monitor", value: "" })
        }
        if (hasPlayers && !hasSaves)
            t.push({ key: "controllers", label: "Controllers", icon: "gamepad", value: String(players) })
        return t
    }
    function openTile(key) {
        returnTo = key
        if (key === "save" || key === "load") {
            savesMode = key
            go("saves")
        } else {
            go(key)
        }
    }

    Rectangle {
        id: mainSheet
        visible: root.page === "main"
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.margins: Theme.sheetInset
        width: Theme.px(780)
        radius: Theme.radiusSheet
        color: Theme.sheet
        opacity: root.shown
        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
        layer.effect: DropShadow {}
        transform: Scale {
            origin.x: mainSheet.width
            origin.y: mainSheet.height / 2
            xScale: 0.94 + 0.06 * root.shown
            yScale: 0.94 + 0.06 * root.shown
        }
        onVisibleChanged: if (visible) root.popInMain()
        Component.onCompleted: if (visible) root.popInMain()
        MouseArea { anchors.fill: parent }

        FocusScope {
            id: mainPage
            anchors.fill: parent
            anchors.margins: Theme.sheetPadding
            focus: root.page === "main"

            // What is playing
            Item {
                id: nowPlaying
                width: parent.width
                height: Theme.px(112)
                Item {
                    id: cover
                    width: Theme.px(84)
                    height: Theme.px(112)
                    readonly property string art: Life.session.art || ""
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.px(14)
                        color: Theme.raised
                        visible: coverImage.status !== Image.Ready
                        Icon { anchors.centerIn: parent; isApp: true; appPath: Life.appIcon; size: Theme.px(44); tint: Theme.accent }
                    }
                    Image {
                        id: coverImage
                        anchors.fill: parent
                        source: cover.art
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(width * 2, height * 2)
                        visible: false
                    }
                    ShaderlessRoundedImage {
                        anchors.fill: parent
                        image: coverImage
                        radius: Theme.px(14)
                        visible: coverImage.status === Image.Ready
                    }
                }
                Column {
                    anchors.left: cover.right
                    anchors.leftMargin: Theme.px(22)
                    anchors.right: clock.left
                    anchors.rightMargin: Theme.px(16)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(8)
                    Label {
                        width: parent.width
                        font.pixelSize: Theme.px(36)
                        font.weight: Font.DemiBold
                        font.letterSpacing: -Theme.px(36) * 0.02
                        text: Life.appLabel
                    }
                    Label {
                        width: parent.width
                        role: "meta"
                        font.pixelSize: Theme.px(20)
                        font.letterSpacing: Theme.px(20) * 0.08
                        color: Theme.muted
                        text: root.metaText
                    }
                }
                Label {
                    id: clock
                    anchors.right: parent.right
                    anchors.top: parent.top
                    role: "clock"
                    font.pixelSize: Theme.px(48)
                    font.letterSpacing: -Theme.px(48) * 0.02
                    text: Clock.text
                }
            }

            // Session actions: the first fills the row, the others share the next.
            Flow {
                id: session
                anchors.top: nowPlaying.bottom
                anchors.topMargin: Theme.px(30)
                width: parent.width
                spacing: Theme.px(14)
                Repeater {
                    id: sessionRepeater
                    model: root.sessionActions
                    FlatButton {
                        required property var modelData
                        required property int index
                        width: index === 0 ? session.width
                             : (session.width - (root.sessionActions.length - 2) * session.spacing) / (root.sessionActions.length - 1)
                        height: Theme.px(76)
                        primary: index === 0
                        danger: !!modelData.danger
                        text: modelData.label
                        iconName: modelData.icon
                        KeyNavigation.up: index > 1 ? null : null
                        Keys.onUpPressed: if (index > 0) sessionRepeater.itemAt(0).forceActiveFocus()
                        Keys.onDownPressed: index === 0 ? sessionRepeater.itemAt(1).forceActiveFocus() : tiles.itemAt(0).forceActiveFocus()
                        Keys.onLeftPressed: if (index > 1) sessionRepeater.itemAt(index - 1).forceActiveFocus()
                        Keys.onRightPressed: if (index > 0 && index < sessionRepeater.count - 1) sessionRepeater.itemAt(index + 1).forceActiveFocus()
                        onActivated: root.act(modelData.key)
                    }
                }
            }

            Label {
                id: quickLabel
                anchors.top: session.bottom
                anchors.topMargin: Theme.px(30)
                role: "body"
                font.pixelSize: Theme.px(22)
                color: Theme.muted
                text: "Quick settings"
            }
            Grid {
                id: grid
                anchors.top: quickLabel.bottom
                anchors.topMargin: Theme.px(16)
                width: parent.width
                columns: 3
                spacing: Theme.px(14)
                readonly property real cell: (width - 2 * spacing) / 3
                Repeater {
                    id: tiles
                    model: root.quick
                    QuickTile {
                        required property var modelData
                        required property int index
                        width: grid.cell
                        text: modelData.label
                        iconName: modelData.icon
                        value: modelData.value || ""
                        warn: !!modelData.warn
                        Keys.onLeftPressed: if (index % 3 > 0) tiles.itemAt(index - 1).forceActiveFocus()
                        Keys.onRightPressed: if (index % 3 < 2 && index + 1 < tiles.count) tiles.itemAt(index + 1).forceActiveFocus()
                        Keys.onUpPressed: index >= 3 ? tiles.itemAt(index - 3).forceActiveFocus()
                                                     : sessionRepeater.itemAt(Math.min(sessionRepeater.count - 1, 1)).forceActiveFocus()
                        Keys.onDownPressed: if (index + 3 < tiles.count) tiles.itemAt(index + 3).forceActiveFocus()
                        onActivated: root.openTile(modelData.key)
                    }
                }
            }

            HintBar {
                anchors.bottom: parent.bottom
                hints: [{ a: "select", t: "Select" }, { a: "back", t: root.resumeText }]
            }
            Keys.onPressed: (event) => {
                if (Theme.isBack(event.key)) {
                    event.accepted = true
                    root.dismiss()
                }
            }
        }
    }

    // ---------------------------------------------------------------- close confirmation
    Sheet {
        visible: root.page === "close"
        focus: visible
        sheetWidth: Theme.px(780)
        title: "Close " + Life.appLabel + "?"
        onBackRequested: root.go("main")
        Column {
            width: parent.width
            spacing: Theme.px(24)
            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                role: "body"
                font.pixelSize: Theme.px(28)
                text: root.stream ? Life.appLabel + " quits on " + (Life.session.hostName || "the host")
                                    + (Life.canSuspend ? ". Suspend instead leaves it running there." : ".")
                                  : root.game ? Life.appLabel + " closes and you return home. Progress you have not saved is lost."
                                  : Life.appLabel + " closes and you return home."
            }
            Row {
                spacing: Theme.px(14)
                FlatButton {
                    id: confirmClose
                    text: root.stopText
                    iconName: "power"
                    danger: true
                    KeyNavigation.right: keepPlaying
                    // Stops the app (and for a stream the game on the host); the menu closes with it.
                    onActivated: root.stream ? Moonlight.stopPlaying() : Life.home()
                }
                FlatButton {
                    id: keepPlaying
                    text: root.resumeText
                    KeyNavigation.left: confirmClose
                    onActivated: root.dismiss()
                }
            }
        }
    }

    // ---------------------------------------------------------------- AirPlay asks
    // A phone starts AirPlay while another app runs: show it (that app is
    // suspended, or closed if it cannot be) or not now (the phone is dropped).
    // A new phone's PIN shows here too.
    signal airplayAccepted()
    signal airplayDeclined()
    Sheet {
        visible: root.page === "airplay"
        focus: visible
        sheetWidth: Theme.px(780)
        backButton: false
        title: AirPlay.state === "pin" ? (AirPlay.device || "iPhone") + " wants to connect"
             : (AirPlay.device || "iPhone") + (AirPlay.mode === "audio" ? " wants to play music" : " wants to mirror")
        hints: [{ a: "select", t: "Select" }, { a: "back", t: "Not now" }]
        onBackRequested: root.airplayDeclined()
        Column {
            width: parent.width
            spacing: Theme.px(30)
            Label {
                visible: AirPlay.state === "pin"
                anchors.horizontalCenter: parent.horizontalCenter
                role: "code"
                font.pixelSize: Theme.px(120)
                font.letterSpacing: Theme.px(36)
                leftPadding: Theme.px(36)
                text: AirPlay.pin
            }
            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                role: "body"
                font.pixelSize: Theme.px(28)
                text: AirPlay.state === "pin" ? "Type this code on the " + (AirPlay.device || "iPhone") + ". It won’t be asked again."
                    : Life.canSuspend ? Life.appLabel + " will be suspended, as when you go home. Resume it from its card."
                    : Life.appLabel + " closes first."
            }
            Column {
                width: parent.width
                spacing: Theme.px(14)
                FlatButton {
                    id: airplayShow
                    visible: AirPlay.state !== "pin"
                    width: parent.width
                    height: Theme.px(76)
                    text: "Show " + (AirPlay.device || "iPhone")
                    iconName: "play"
                    KeyNavigation.down: airplayNotNow
                    onActivated: root.airplayAccepted()
                }
                FlatButton {
                    id: airplayNotNow
                    width: parent.width
                    height: Theme.px(76)
                    text: "Not now"
                    KeyNavigation.up: airplayShow
                    onActivated: root.airplayDeclined()
                }
            }
        }
    }

    // ---------------------------------------------------------------- menus
    Loader {
        id: subLoader
        anchors.fill: parent
        active: root.page !== "main" && root.page !== "close" && root.page !== "airplay"
        sourceComponent: {
            switch (root.page) {
            case "bluetooth": return btPage
            case "sound": return soundPage
            case "network": return netPage
            case "controllers": return controllersPage
            case "players": return playersPage
            case "stream": return streamPage
            case "host": return hostPage
            case "saves": return savesPage
            default: return null
            }
        }
        onLoaded: Qt.callLater(root.focusPage)
    }
    Component { id: btPage; BluetoothView { onCloseRequested: root.go("main") } }
    Component { id: soundPage; SoundView { onCloseRequested: root.go("main") } }
    Component { id: netPage; NetworkView { onCloseRequested: root.go("main") } }
    Component { id: controllersPage; ControllersView { onCloseRequested: root.go("main") } }
    Component {
        id: playersPage
        PlayersView {
            title: root.app.playersLabel || "Players"
            slotCount: root.app.players || 4
            onCloseRequested: root.go("main")
            onPairRequested: root.go("bluetooth")
        }
    }
    Component { id: streamPage; StreamView { onCloseRequested: root.go("main") } }
    Component {
        id: hostPage
        HostView {
            onCloseRequested: root.go("main")
            onOtherHostsRequested: root.showHostsRequested()
        }
    }
    Component { id: savesPage; SaveStatesView { mode: root.savesMode; onCloseRequested: root.go("main") } }
}
