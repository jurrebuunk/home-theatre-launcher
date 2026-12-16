import QtQuick

// Home: the focused app's picture fills the screen (Main draws it from
// `backdrop`), its name big on it, the pill for what A does (Library or
// Open) and, for a library, Continue with the last game; below, one row of
// tiles per section (Cfg.sections), each scrolling sideways.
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

    // Rows (Cfg.sections): each scrolls sideways and remembers its card;
    // Up/Down move between rows. Past the first row the hero fades and the
    // focused row moves up under the status row.
    readonly property var sections: Cfg.sections
    property int focusedRow: 0

    function rowItem(s) { return sectionRepeater.itemAt(s) }
    function focusTile(i) {
        i = Math.max(0, Math.min(count - 1, i))
        for (let s = 0; s < sections.length; ++s) {
            const pos = sections[s].apps.indexOf(i)
            if (pos >= 0 && rowItem(s)) {
                rowItem(s).focusAt(pos)
                return
            }
        }
        status.firstItem.forceActiveFocus()
    }
    function focusRow(s) {
        if (s < 0)
            heroPrimary.forceActiveFocus()
        else if (s < sections.length && rowItem(s))
            rowItem(s).focusAt(-1)
    }
    function openSearch(text) { root.searchRequested(text || "") }
    signal searchRequested(string text)

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Search) {
            event.accepted = true
            root.openSearch("")
        }
    }

    StatusRow {
        id: status
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Theme.safeY
        anchors.rightMargin: Theme.safeX
        onOpenSearch: root.openSearch("")
        onOpenBluetooth: root.openBluetooth()
        onOpenNetwork: root.openNetwork()
        onOpenSound: root.openSound()
        onDownPressed: root.focusedRow > 0 ? root.focusRow(root.focusedRow) : heroPrimary.forceActiveFocus()
    }

    // ------------------------------------------------------------ hero
    Column {
        id: heroColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.safeX
        y: Theme.px(220)
        spacing: Theme.px(24)
        opacity: root.focusedRow <= 0 ? 1 : 0
        visible: root.hero !== null && opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.focusMs } }
        // Just the app's name; the last game shows as the background.
        Label {
            role: "hero"
            font.pixelSize: Theme.px(120)
            width: parent.width
            maximumLineCount: 1
            text: root.app ? root.app.label : ""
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
                Keys.onUpPressed: status.firstItem.forceActiveFocus()
                Keys.onDownPressed: root.focusRow(0)
                onActivated: root.primary(root.current)
            }
            FlatButton {
                id: heroContinue
                visible: root.hero && root.hero.continueText !== ""
                onPicture: true
                text: root.hero ? root.hero.continueText : ""
                iconName: "play"
                KeyNavigation.left: heroPrimary
                Keys.onUpPressed: status.firstItem.forceActiveFocus()
                Keys.onDownPressed: root.focusRow(0)
                onActivated: root.resume(root.current)
            }
        }
    }

    // ------------------------------------------------------------ rows
    readonly property real tileItemHeight: Theme.px(Theme.layout.tile.height) + Theme.px(22) + Theme.px(36)
    readonly property real lift: Theme.px(Theme.layout.tile.height) * (Theme.focusScale - 1)
    readonly property real rowGap: Theme.px(40)
    // First row: its tiles end above the bottom, the next row's heading peeks.
    readonly property real firstRowY: height - (sections.length > 1 ? Theme.px(120) : Theme.px(64))
                                      - (rowItem(0) ? rowItem(0).height : 0)
    // Further rows: the focused one just under the status row.
    readonly property real focusedRowY: Theme.safeY + Theme.px(96)

    Column {
        id: rowsColumn
        x: 0
        width: parent.width
        spacing: root.rowGap
        y: root.focusedRow <= 0 || !root.rowItem(root.focusedRow) ? root.firstRowY
           : root.focusedRowY - root.rowItem(root.focusedRow).y
        Behavior on y { NumberAnimation { duration: Theme.focusMs; easing.type: Easing.OutCubic } }

        Repeater {
            id: sectionRepeater
            model: root.sections
            FocusScope {
                id: section
                required property var modelData
                required property int index
                readonly property alias list: list
                width: rowsColumn.width
                height: heading.height + (heading.visible ? Theme.px(18) : 0) + list.height
                // Rows above the focused one scroll away under the status row.
                opacity: index < root.focusedRow ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.focusMs } }

                // pos < 0: the card this row had last.
                function focusAt(pos) {
                    if (pos >= 0)
                        list.currentIndex = pos
                    list.forceActiveFocus()
                }

                Label {
                    id: heading
                    x: Theme.safeX
                    visible: text !== ""
                    height: visible ? implicitHeight : 0
                    font.pixelSize: Theme.px(28)
                    font.weight: Font.DemiBold
                    color: Theme.heading
                    text: section.modelData.label || ""
                }
                ListView {
                    id: list
                    anchors.top: heading.bottom
                    anchors.topMargin: heading.visible ? Theme.px(18) : 0
                    width: parent.width
                    // Room above for the lifted card.
                    height: root.tileItemHeight + root.lift
                    orientation: ListView.Horizontal
                    model: section.modelData.apps
                    spacing: Theme.px(Theme.layout.gap)
                    leftMargin: Theme.safeX
                    rightMargin: Theme.safeX
                    clip: false
                    interactive: false
                    keyNavigationEnabled: true
                    highlightFollowsCurrentItem: false
                    boundsBehavior: Flickable.StopAtBounds
                    onActiveFocusChanged: if (activeFocus) root.focusedRow = section.index

                    // Scroll only as far as needed to keep the focused card
                    // and one neighbour inside the safe area.
                    readonly property real step: Theme.px(Theme.layout.tile.width) + spacing
                    onCurrentIndexChanged: Qt.callLater(keepInView)
                    onWidthChanged: Qt.callLater(keepInView)
                    function keepInView() {
                        if (currentIndex < 0 || width <= 0)
                            return
                        const cardX = currentIndex * step
                        const visX = cardX - contentX
                        const maxVis = Math.max(Theme.safeX, width - Theme.safeX - 2 * step + spacing)
                        let target = contentX
                        if (visX < Theme.safeX + (currentIndex > 0 ? step / 2 : 0))
                            target = cardX - Theme.safeX - (currentIndex > 0 ? step / 2 : 0)
                        else if (visX > maxVis)
                            target = cardX - maxVis
                        target = Math.max(-leftMargin, Math.min(target, Math.max(-leftMargin, contentWidth - width + rightMargin)))
                        if (Math.abs(target - contentX) > 0.5) {
                            scroll.to = target
                            scroll.restart()
                        }
                    }
                    NumberAnimation { id: scroll; target: list; property: "contentX"; duration: Theme.focusMs; easing.type: Easing.OutCubic }

                    delegate: FocusScope {
                        id: cell
                        required property var modelData
                        required property int index
                        width: tile.width
                        height: list.height
                        z: tile.activeFocus ? 2 : 0
                        AppTile {
                            id: tile
                            anchors.bottom: parent.bottom
                            focus: true
                            app: Cfg.apps[cell.modelData]
                            index: cell.modelData
                            rowFocused: list.activeFocus
                            onActiveFocusChanged: if (activeFocus) {
                                root.current = cell.modelData
                                list.currentIndex = cell.index // also after a click
                            }
                            onActivated: root.primary(cell.modelData)
                            onLibrary: root.library(cell.modelData)
                        }
                    }
                    Keys.onUpPressed: root.focusRow(section.index - 1)
                    Keys.onDownPressed: root.focusRow(section.index + 1)
                }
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
