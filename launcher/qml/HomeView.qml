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
    // X on a suspended game: Main asks before closing it.
    signal closeConfirmRequested(string id, string title)

    readonly property int count: Cfg.apps.length
    property int current: Math.max(0, Math.min(count - 1, Life.lastIndex))
    readonly property var app: count > 0 ? Cfg.apps[current] : null
    readonly property var hero: (Info.revision, MediaArt.revision, Life.suspended, heroFor(app, Prefs.recent))
    readonly property string backdrop: hero ? hero.art : ""

    // A on a tile opens the library (or the app); Menu (or Y) continues the
    // last game. The hints under the title say which applies.
    function suspendedFor(id) {
        const list = Life.suspended
        for (let i = 0; i < list.length; ++i)
            if (list[i].id === id)
                return list[i]
        return null
    }
    // The app's own picture: a fanart.tv backdrop it names, else its image.
    function appBackdrop(a) {
        const f = a.backdropFanart || {}
        if (f.kind && (a.backdropOn || []).indexOf("home") >= 0) {
            const url = MediaArt.backdrop(f.kind, f.id)
            if (url !== "")
                return url
        }
        return Theme.picture(a.backdrop)
    }
    function heroFor(a, recent) {
        if (!a)
            return null
        const r = recent[a.id]
        const lib = a.type === "moonlight" || a.type === "library"
        const s = suspendedFor(a.id)
        const sTitle = s ? (s.title !== "" ? s.title : a.label) : ""
        const played = lib && r && r.title
        // The last game's logo, description and background (game info).
        const info = !played ? ({}) : a.type === "moonlight" ? Info.info("stream", r.title)
                                    : Info.info("wii", r.title, r.file || "")
        return {
            title: played ? r.title : a.label,
            logo: info.logo || "",
            description: info.description || "",
            action: s ? "Resume " + sTitle : lib ? "Library" : "Open",
            icon: lib ? "" : "play",
            continueText: s && lib ? "Library" : played && !s ? "Continue " + r.title : "",
            closeText: !s ? "" : lib ? "Close " + sTitle : "Close",
            art: info.hero || (played && r.art) || appBackdrop(a)
        }
    }

    // X on a suspended card: a game asks first (unsaved progress), an app closes.
    function closeApp(i) {
        const a = Cfg.apps[i]
        const s = suspendedFor(a.id)
        if (!s)
            return
        if (a.type === "moonlight" || a.type === "library")
            root.closeConfirmRequested(a.id, s.title !== "" ? s.title : a.label)
        else
            Life.closeSuspended(a.id)
    }
    function primary(i) {
        const a = Cfg.apps[i]
        if (suspendedFor(a.id)) {
            Life.resume(a.id) // still running: OK picks it up again (Menu opens the library)
            return
        }
        if (a.type === "moonlight")
            root.openMoonlight(i)
        else if (a.type === "library" || a.type === "files")
            root.openLibrary(i)
        else
            Life.launch(a.id)
    }
    // Menu on home (Overlay.launcherMenu or Qt.Key_Menu): once per press,
    // although a remote can deliver both.
    property double lastResume: 0
    function resume(i) {
        const now = Date.now()
        if (now - lastResume < 600)
            return
        lastResume = now
        const a = Cfg.apps[i]
        const r = Prefs.recent[a.id]
        if (a.type === "files") {
            root.openLibrary(i)
            return
        }
        if (suspendedFor(a.id)) {
            if (a.type === "moonlight")
                root.openMoonlight(i)
            else if (a.type === "library")
                root.openLibrary(i)
            else
                Life.resume(a.id)
            return
        }
        if (a.type === "moonlight") {
            if (Moonlight.continueRecent() !== "")
                root.openMoonlight(i)
        } else if (a.type === "library" && r && r.file) {
            Games.play(a.id, r.file)
        }
    }

    // Rows (Cfg.sections): each scrolls sideways and remembers its card;
    // Up/Down move between rows. The focused row always sits under the
    // hero; rows above it fade out, the next one peeks in at the bottom.
    // Apps that are not on home (AirPlay) get a card at the start of the
    // first row while they are suspended.
    readonly property var sections: {
        const extra = []
        for (const s of Life.suspended) {
            const i = Cfg.apps.findIndex(a => a.id === s.id)
            if (i >= 0 && Cfg.apps[i].hidden)
                extra.push(i)
        }
        const base = Cfg.sections
        if (extra.length === 0 || base.length === 0)
            return base
        const first = Object.assign({}, base[0], { apps: extra.concat(base[0].apps) })
        return [first].concat(base.slice(1))
    }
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
            status.firstItem.forceActiveFocus()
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
        onDownPressed: root.focusRow(Math.max(0, root.focusedRow))
    }

    // ------------------------------------------------------------ hero
    // Top left: what the buttons do on the focused card. A opens (or the
    // library), Menu continues the last game.
    HintBar {
        anchors.left: parent.left
        anchors.leftMargin: Theme.safeX
        anchors.verticalCenter: status.verticalCenter
        hints: {
            if (!root.hero)
                return []
            const h = [{ a: "select", t: root.hero.action }]
            if (root.hero.continueText !== "")
                h.push({ a: "menu", t: root.hero.continueText })
            if (root.hero.closeText !== "")
                h.push({ a: "delete", t: root.hero.closeText })
            return h
        }
    }

    Column {
        id: heroColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.safeX
        y: root.sections.length > 1 ? Theme.px(120) : Theme.px(220)
        spacing: Theme.px(24)
        visible: root.hero !== null
        // Just the app's name; the last game shows as the background.
        Label {
            role: "hero"
            font.pixelSize: Theme.px(120)
            width: parent.width
            maximumLineCount: 1
            text: root.app ? root.app.label : ""
        }
    }

    // ------------------------------------------------------------ rows
    readonly property real tileItemHeight: Theme.px(Theme.layout.tile.height)
    // Room for the focus ring around a card.
    readonly property real lift: Theme.focusOffset + Theme.focusWidth
    readonly property real rowGap: Theme.px(22)
    // The focused row sits right under the hero; the rows after it fill the
    // rest of the screen. A single row stays at the bottom.
    readonly property real firstRowY: sections.length > 1 ? heroColumn.y + heroColumn.height + Theme.px(30)
                                      : height - Theme.px(64) - (rowItem(0) ? rowItem(0).height : 0)

    // Remote / controller: the focused row scrolls to the top of the page.
    // Mouse: hovering only moves focus. Resting the pointer near the bottom
    // (or the top of the rows) scrolls the page, at a row's left or right
    // end scrolls that row: slowly at first, then faster.
    onFocusedRowChanged: if (!Theme.pointerMoved()) page.scrollToRow(focusedRow)

    // ------------------------------------------------------------ the wheel
    // Anywhere on the page: one notch moves one row, like the arrow keys
    // (touchpads add up to a notch first). Tilt or Shift + wheel scrolls the
    // row under the pointer (else the focused one) sideways, quickly.
    property real wheelSum: 0
    property int wheelRow: -1
    WheelHandler {
        target: null
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: (event) => root.wheel(event)
    }
    function rowAtPointer() {
        for (let s = 0; s < sections.length; ++s) {
            const l = rowItem(s) ? rowItem(s).list : null
            if (!l)
                continue
            const q = l.mapFromItem(null, Theme.pointerX, Theme.pointerY)
            if (q.y >= 0 && q.y <= l.height)
                return s
        }
        return focusedRow
    }
    // The row nearest the top of the page right now.
    function topRow() {
        let best = 0
        for (let s = 0; s < sections.length; ++s)
            if (rowItem(s) && rowItem(s).y <= page.contentY + 1)
                best = s
        return best
    }
    function wheel(event) {
        const sideways = (event.modifiers & Qt.ShiftModifier) ? event.angleDelta.y : event.angleDelta.x
        if (sideways !== 0) {
            const r = rowItem(rowAtPointer())
            const l = r ? r.list : null
            if (l) {
                const minX = l.originX - l.leftMargin
                const maxX = Math.max(minX, l.originX + l.contentWidth + l.rightMargin - l.width)
                l.contentX = Math.max(minX, Math.min(l.contentX - sideways * 3, maxX))
            }
            return
        }
        if (sections.length < 2)
            return
        if (wheelRow < 0 || !vscroll.running)
            wheelRow = topRow()
        wheelSum += event.angleDelta.y
        if (Math.abs(wheelSum) < 120)
            return
        const step = wheelSum > 0 ? -1 : 1
        wheelSum = 0
        const next = Math.max(0, Math.min(sections.length - 1, wheelRow + step))
        if (step > 0 && page.contentY >= page.contentHeight - page.height - 0.5)
            return // the last rows are already in view
        wheelRow = next
        page.scrollToRow(next)
    }

    // ------------------------------------------------------------ edge scrolling
    readonly property real edgeZone: Theme.px(130)
    readonly property real edgeStart: Theme.px(1.5)   // px per tick (60/s)
    readonly property real edgeMax: Theme.px(16)
    readonly property real edgeAccel: Theme.px(0.1)   // per tick: ~2.5 s to full speed
    property var edgeTarget: null
    property real edgeSpeed: 0
    function findEdge() {
        if (!Theme.pointerInside || !Theme.pointerActive)
            return null
        const p = root.mapFromItem(null, Theme.pointerX, Theme.pointerY)
        if (p.y > height - edgeZone && p.y > page.y && !page.atYEnd)
            return { flick: page, axis: "y", dir: 1 }
        if (p.y > page.y - Theme.px(40) && p.y < page.y + Theme.px(90) && page.contentY > 0.5)
            return { flick: page, axis: "y", dir: -1 }
        for (let s = 0; s < sections.length; ++s) {
            const l = rowItem(s) ? rowItem(s).list : null
            if (!l)
                continue
            const q = l.mapFromItem(null, Theme.pointerX, Theme.pointerY)
            if (q.y < 0 || q.y > l.height)
                continue
            if (p.x < edgeZone && !l.atXBeginning)
                return { flick: l, axis: "x", dir: -1 }
            if (p.x > width - edgeZone && !l.atXEnd)
                return { flick: l, axis: "x", dir: 1 }
            break
        }
        return null
    }
    Timer {
        interval: 16
        repeat: true
        running: root.visible && Theme.pointerActive && Theme.pointerInside
        onRunningChanged: if (!running) { root.edgeTarget = null; Theme.pointerHold = false }
        onTriggered: {
            const t = root.findEdge()
            if (!t || !root.edgeTarget || t.flick !== root.edgeTarget.flick || t.dir !== root.edgeTarget.dir)
                root.edgeSpeed = root.edgeStart
            else
                root.edgeSpeed = Math.min(root.edgeMax, root.edgeSpeed + root.edgeAccel)
            root.edgeTarget = t
            Theme.pointerHold = t !== null
            if (!t)
                return
            const f = t.flick
            if (t.axis === "y") {
                vscroll.stop()
                f.contentY = Math.max(0, Math.min(f.contentY + t.dir * root.edgeSpeed, f.contentHeight - f.height))
            } else {
                const minX = f.originX - f.leftMargin
                const maxX = Math.max(minX, f.originX + f.contentWidth + f.rightMargin - f.width)
                f.contentX = Math.max(minX, Math.min(f.contentX + t.dir * root.edgeSpeed, maxX))
            }
        }
    }

    Flickable {
        id: page
        y: root.firstRowY
        width: parent.width
        height: parent.height - y
        clip: true
        contentWidth: width
        contentHeight: rowsColumn.height + Theme.px(48)
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        interactive: false
        function scrollToRow(s) {
            const r = root.rowItem(s)
            if (!r)
                return
            const target = Math.max(0, Math.min(r.y, contentHeight - height))
            if (Math.abs(target - contentY) > 0.5) {
                vscroll.to = target
                vscroll.restart()
            }
        }
        NumberAnimation { id: vscroll; target: page; property: "contentY"; duration: Theme.focusMs; easing.type: Easing.OutCubic }

    Column {
        id: rowsColumn
        width: page.width
        spacing: root.rowGap

        Repeater {
            id: sectionRepeater
            model: root.sections
            FocusScope {
                id: section
                required property var modelData
                required property int index
                readonly property alias list: list
                width: rowsColumn.width
                height: heading.height + (heading.visible ? Theme.px(10) : 0) + list.height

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
                    anchors.topMargin: heading.visible ? Theme.px(10) : 0
                    width: parent.width
                    // Room around the card for its focus ring.
                    height: root.tileItemHeight + 2 * root.lift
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
                        if (currentIndex < 0 || width <= 0 || Theme.pointerMoved())
                            return // the mouse moved focus: leave the row where it is
                        page.scrollToRow(section.index)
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
                            anchors.verticalCenter: parent.verticalCenter
                            focus: true
                            app: Cfg.apps[cell.modelData]
                            index: cell.modelData
                            onActiveFocusChanged: if (activeFocus) {
                                root.current = cell.modelData
                                list.currentIndex = cell.index // also after a click
                            }
                            onActivated: root.primary(cell.modelData)
                            showLabel: false
                            onLibrary: root.resume(cell.modelData)
                            onCloseRequested: root.closeApp(cell.modelData)
                        }
                    }
                    Keys.onUpPressed: root.focusRow(section.index - 1)
                    Keys.onPressed: (event) => {
                        if (event.key === Qt.Key_Menu) {
                            event.accepted = true
                            root.resume(root.current)
                        }
                    }
                    Keys.onDownPressed: root.focusRow(section.index + 1)
                }
            }
        }
    }
    } // page

    Label {
        visible: root.count === 0
        anchors.centerIn: parent
        role: "body"
        color: Theme.muted
        text: "No apps configured"
    }
}
