import QtQuick

// Home: the focused app's picture fills the screen (Main draws it from
// `backdrop`), its name big on it, the pill for what A does (Library or
// Open) and, for a library, Continue with the last game; one row of tiles.
FocusScope {
    id: root
    signal openBluetooth()
    signal openNetwork()
    signal openSound()
    signal openMoonlight(int index)
    signal openLibrary(int index)

    readonly property int count: Cfg.apps.length
    property int current: Math.max(0, Math.min(count - 1, Life.lastIndex))
    readonly property var app: count > 0 ? Cfg.apps[current] : null
    readonly property var hero: (Info.revision, heroFor(app, Prefs.recent))
    readonly property string backdrop: hero ? hero.art : ""

    // A on a tile opens the library (or the app); Continue for the last game
    // is the second pill above, reached by moving up.
    function heroFor(a, recent) {
        if (!a)
            return null
        const r = recent[a.id]
        const lib = a.type === "moonlight" || a.type === "library"
        const played = lib && r && r.title
        // The last game's logo, description and background (game info).
        const info = !played ? ({}) : a.type === "moonlight" ? Info.info("stream", r.title)
                                    : Info.info("wii", r.title, r.file || "")
        return {
            title: played ? r.title : a.label,
            logo: info.logo || "",
            description: info.description || "",
            action: lib ? "Library" : "Open",
            icon: lib ? "" : "play",
            continueText: played ? "Continue " + r.title : "",
            art: info.hero || (played && r.art) || Theme.picture(a.backdrop)
        }
    }

    function primary(i) {
        const a = Cfg.apps[i]
        if (a.type === "moonlight")
            root.openMoonlight(i)
        else if (a.type === "library")
            root.openLibrary(i)
        else
            Life.launch(a.id)
    }
    function resume(i) {
        const a = Cfg.apps[i]
        const r = Prefs.recent[a.id]
        if (a.type === "moonlight") {
            if (Moonlight.continueRecent() !== "")
                root.openMoonlight(i)
        } else if (a.type === "library" && r && r.file) {
            Games.play(a.id, r.file)
        }
    }
    function library(i) {
        const a = Cfg.apps[i]
        if (a.type === "moonlight")
            root.openMoonlight(i)
        else if (a.type === "library")
            root.openLibrary(i)
    }

    function focusTile(i) {
        const item = tiles.itemAt(Math.max(0, Math.min(count - 1, i)))
        if (item)
            item.forceActiveFocus()
        else
            status.bluetoothItem.forceActiveFocus()
    }

    StatusRow {
        id: status
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Theme.safeY
        anchors.rightMargin: Theme.safeX
        onOpenBluetooth: root.openBluetooth()
        onOpenNetwork: root.openNetwork()
        onOpenSound: root.openSound()
        onDownPressed: heroPrimary.forceActiveFocus()
    }

    // ------------------------------------------------------------ hero
    Column {
        id: heroColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.safeX
        y: Theme.px(150)
        spacing: Theme.px(24)
        visible: root.hero !== null
        GameHero {
            width: parent.width
            height: implicitHeight
            titleSize: Theme.px(120)
            logo: root.hero ? root.hero.logo : ""
            title: root.hero ? root.hero.title : ""
            description: root.hero ? root.hero.description : ""
        }
        Item { width: 1; height: Theme.px(2) }
        Row {
            spacing: Theme.px(16)
            FlatButton {
                id: heroPrimary
                primary: true
                text: root.hero ? root.hero.action : ""
                iconName: root.hero ? root.hero.icon : ""
                KeyNavigation.right: heroContinue.visible ? heroContinue : null
                Keys.onUpPressed: status.bluetoothItem.forceActiveFocus()
                Keys.onDownPressed: root.focusTile(root.current)
                onActivated: root.primary(root.current)
            }
            FlatButton {
                id: heroContinue
                visible: root.hero && root.hero.continueText !== ""
                onPicture: true
                text: root.hero ? root.hero.continueText : ""
                iconName: "play"
                KeyNavigation.left: heroPrimary
                Keys.onUpPressed: status.bluetoothItem.forceActiveFocus()
                Keys.onDownPressed: root.focusTile(root.current)
                onActivated: root.resume(root.current)
            }
        }
    }

    // ------------------------------------------------------------ tiles
    Row {
        id: row
        anchors.left: parent.left
        anchors.leftMargin: Theme.safeX
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.px(64)
        spacing: Theme.px(Theme.layout.gap)
        readonly property bool anyFocus: {
            for (let i = 0; i < tiles.count; ++i)
                if (tiles.itemAt(i) && tiles.itemAt(i).activeFocus)
                    return true
            return false
        }
        Repeater {
            id: tiles
            model: Cfg.apps
            AppTile {
                app: modelData
                index: model.index
                rowFocused: row.anyFocus
                onActiveFocusChanged: if (activeFocus) root.current = index
                onActivated: root.primary(index)
                onLibrary: root.library(index)
                KeyNavigation.left: index > 0 ? tiles.itemAt(index - 1) : null
                KeyNavigation.right: index < tiles.count - 1 ? tiles.itemAt(index + 1) : null
                Keys.onUpPressed: heroPrimary.forceActiveFocus()
            }
        }
    }

    Label {
        visible: root.count === 0
        anchors.centerIn: parent
        role: "body"
        color: Theme.muted
        text: "No apps configured"
    }
}
