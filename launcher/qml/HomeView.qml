import QtQuick

// Home: the focused app's picture fills the screen (Main draws it from
// `backdrop`), a big title says what A does — Continue the last game, open
// the library or the app — and one row of tiles sits at the bottom.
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
    readonly property var hero: heroFor(app, Prefs.recent)
    readonly property string backdrop: hero ? hero.art : ""

    function heroFor(a, recent) {
        if (!a)
            return null
        const r = recent[a.id]
        const lib = a.type === "moonlight" || a.type === "library"
        const label = a.label.toUpperCase()
        if (lib && r && r.title)
            return {
                meta: a.type === "moonlight" ? label + (r.hostName ? " · " + r.hostName.toUpperCase() : "")
                                             : label + " · LAST PLAYED",
                title: r.title, action: "Continue", icon: "play", art: r.art || Theme.picture(a.backdrop),
                hasLibrary: true
            }
        return {
            meta: a.meta || label,
            title: a.label,
            action: lib ? "Library" : "Open",
            icon: lib ? "" : "play",
            art: Theme.picture(a.backdrop),
            hasLibrary: false
        }
    }

    // A on a tile: what the hero says.
    function primary(i) {
        const a = Cfg.apps[i]
        const h = heroFor(a, Prefs.recent)
        if (a.type === "moonlight") {
            if (h.action === "Continue" && Moonlight.continueRecent() === "")
                return
            root.openMoonlight(i)
        } else if (a.type === "library") {
            const r = Prefs.recent[a.id]
            if (h.action === "Continue" && r && r.file)
                Games.play(a.id, r.file)
            else
                root.openLibrary(i)
        } else {
            Life.launch(a.id)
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
        anchors.leftMargin: Theme.safeX
        y: Theme.px(220)
        width: Theme.px(1100)
        spacing: Theme.px(24)
        visible: root.hero !== null
        Label {
            role: "meta"
            width: parent.width
            text: root.hero ? root.hero.meta : ""
        }
        Label {
            role: "hero"
            font.pixelSize: Theme.px(120)
            width: parent.width
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            text: root.hero ? root.hero.title : ""
        }
        Item { width: 1; height: Theme.px(2) }
        Row {
            spacing: Theme.px(16)
            FlatButton {
                id: heroPrimary
                primary: true
                text: root.hero ? root.hero.action : ""
                iconName: root.hero ? root.hero.icon : ""
                KeyNavigation.right: heroLibrary.visible ? heroLibrary : null
                Keys.onUpPressed: status.bluetoothItem.forceActiveFocus()
                Keys.onDownPressed: root.focusTile(root.current)
                onActivated: root.primary(root.current)
            }
            FlatButton {
                id: heroLibrary
                visible: root.hero && root.hero.hasLibrary
                onPicture: true
                text: "Library"
                KeyNavigation.left: heroPrimary
                Keys.onUpPressed: status.bluetoothItem.forceActiveFocus()
                Keys.onDownPressed: root.focusTile(root.current)
                onActivated: root.library(root.current)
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
