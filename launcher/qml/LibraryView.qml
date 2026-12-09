import QtQuick

// Game library of an app with type "library" (e.g. Dolphin for the Wii):
// the focused game's box art fills the screen, its name big on the
// picture, one row of box art below (A plays).
FocusScope {
    id: root
    property var app: null
    property string debugView
    signal closeRequested()

    readonly property bool showGrid: gameModel.count > 0
    readonly property var focused: showGrid && row.currentIndex >= 0 && row.currentIndex < gameModel.count
                                   ? gameModel.get(row.currentIndex) : null
    readonly property string backdrop: focused && focused.art ? focused.art : Theme.picture(app ? app.backdrop : "")
    readonly property real scrim: Theme.layout.backdrop.scrim

    function focusDefault() {
        if (showGrid) row.forceActiveFocus()
        else header.backItem.forceActiveFocus()
    }
    ListModel { id: gameModel }
    function reload() {
        const keep = focused ? focused.path : (root.app && Prefs.recent[root.app.id] ? Prefs.recent[root.app.id].file : "")
        const games = root.app ? Games.games(root.app.id) : []
        gameModel.clear()
        for (const g of games)
            gameModel.append({ name: g.name, path: g.path, art: g.art || "", running: false })
        const i = games.findIndex(g => g.path === keep)
        row.currentIndex = games.length > 0 ? Math.max(0, i) : -1
    }
    function play(i) {
        if (root.app && i >= 0 && i < gameModel.count)
            Games.play(root.app.id, gameModel.get(i).path)
    }

    // Rescan when back from a game (files may have been added meanwhile).
    readonly property bool live: Life.state === "launcher"
    onLiveChanged: if (live) reload()
    Component.onCompleted: reload()
    MouseArea { anchors.fill: parent }

    LibraryHeader {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: Theme.safeY
        anchors.leftMargin: Theme.safeX
        anchors.rightMargin: Theme.safeX
        title: root.app ? root.app.label : ""
        titleIcon: "wii-remote"
        onBackRequested: root.closeRequested()
        onDownPressed: root.focusDefault()
        // Players: one light per connected controller (Wii Remote LEDs).
        Item {
            visible: root.app && root.app.saveSlots > 0
            height: Theme.px(60)
            width: leds.width + Theme.px(48)
            Rectangle { anchors.fill: parent; radius: height / 2; color: Theme.onPicture }
            Row {
                id: leds
                anchors.centerIn: parent
                spacing: Theme.px(5)
                Repeater {
                    model: 4
                    Rectangle {
                        width: Theme.px(14)
                        height: Theme.px(8)
                        radius: Theme.px(2)
                        color: index < Input.controllers.length ? Theme.accent : Theme.faint
                    }
                }
            }
        }
    }

    Column {
        anchors.left: parent.left
        anchors.leftMargin: Theme.safeX
        y: Theme.px(210)
        width: Theme.px(1300)
        spacing: Theme.px(22)
        Label {
            role: "meta"
            text: root.app ? root.app.label + (root.showGrid ? "" : "") : ""
        }
        Label {
            role: "hero"
            width: parent.width
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            text: root.focused ? root.focused.name : "No games found"
        }
        Label {
            visible: !root.showGrid
            role: "body"
            font.pixelSize: Theme.px(28)
            width: parent.width
            wrapMode: Text.WordWrap
            text: "Put game files in the library folder."
        }
    }

    GameRow {
        id: row
        visible: root.showGrid
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.px(40)
        model: gameModel
        onUpPressed: header.backItem.forceActiveFocus()
        onPlayed: (i) => root.play(i)
    }
    HintBar {
        visible: !root.showGrid
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: Theme.safeX
        anchors.bottomMargin: Theme.safeY
        hints: [{ a: "back", t: "Back" }]
    }

    Keys.onPressed: (event) => {
        if (!Theme.isBack(event.key))
            return
        event.accepted = true
        root.closeRequested()
    }
}
