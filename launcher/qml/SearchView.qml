import QtQuick

// Search: the on-screen keyboard in a sheet on the right, the apps that
// match on the left as home cards (one per row), updated while typing.
// Focus starts on the first result; Right goes to the keyboard, Left from
// its first column comes back. A on a result or Open (Menu) opens it; Back
// closes.
FocusScope {
    id: root
    readonly property bool textEntry: true // physical letters stay letters (KeyAliases)
    property string initialText
    signal closeRequested()
    signal openApp(int index)

    readonly property string backdrop: ""
    // Start on the first result; the keyboard is one press Right away.
    function focusDefault() {
        if (results.length > 0) {
            list.currentIndex = 0
            list.forceActiveFocus()
        } else {
            entry.focusDefault()
        }
    }

    // Every word must start a word of the label, or appear in the label,
    // description or type; label prefixes rank first.
    function matches(q) {
        const words = q.toLowerCase().split(/\s+/).filter(w => w !== "")
        const out = []
        for (let i = 0; i < Cfg.apps.length; ++i) {
            const a = Cfg.apps[i]
            if (a.hidden)
                continue
            const label = (a.label || "").toLowerCase()
            const hay = label + " " + (a.description || "").toLowerCase() + " " + (a.type || "") + " " + a.id
            if (!words.every(w => hay.includes(w)))
                continue
            let rank = 2
            if (words.length > 0 && label.startsWith(words[0]))
                rank = 0
            else if (words.length > 0 && label.split(/\s+/).some(p => p.startsWith(words[0])))
                rank = 1
            out.push({ index: i, rank: rank })
        }
        out.sort((x, y) => x.rank - y.rank || x.index - y.index)
        return out.map(r => r.index)
    }
    readonly property var results: matches(entry.text)

    function openResult(pos) {
        if (pos >= 0 && pos < results.length)
            root.openApp(results[pos])
    }

    Component.onCompleted: entry.text = initialText

    TextEntry {
        id: entry
        anchors.fill: parent
        focus: true
        title: "Search"
        iconName: "search"
        submitText: "Open"
        maxLength: 40
        hint: root.results.length === 0 ? "No apps match" : ""
        onSubmitted: root.openResult(list.currentIndex >= 0 ? list.currentIndex : 0)
        onCancelled: root.closeRequested()
        onLeftEdge: if (root.results.length > 0) list.forceActiveFocus()
    }

    // Results, left of the sheet.
    Item {
        id: area
        anchors.left: parent.left
        anchors.leftMargin: Theme.safeX
        anchors.right: parent.right
        anchors.rightMargin: Theme.sheetWidth + Theme.sheetInset + Theme.px(48)
        anchors.top: parent.top
        anchors.topMargin: Theme.safeY + Theme.px(40)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.safeY

        Label {
            id: heading
            role: "title"
            // The focused (or first) result's name: the cards carry only logos.
            text: list.currentIndex >= 0 && root.results.length > 0
                  ? Cfg.apps[root.results[Math.min(list.currentIndex, root.results.length - 1)]].label
                  : entry.text === "" ? "All apps" : "No results"
        }
        // One home card per row, shorter; the margins keep the focus ring
        // inside the clip.
        ListView {
            FastWheel {}
            id: list
            readonly property real pad: Theme.focusOffset + Theme.focusWidth + Theme.px(2)
            anchors.top: heading.bottom
            anchors.topMargin: Theme.px(28) - pad
            anchors.left: parent.left
            anchors.leftMargin: -pad
            anchors.right: parent.right
            anchors.rightMargin: -pad
            anchors.bottom: parent.bottom
            leftMargin: pad
            topMargin: pad
            bottomMargin: pad
            spacing: Theme.px(20)
            model: root.results
            clip: true
            interactive: true // drag / wheel with the mouse
            keyNavigationEnabled: true
            highlightFollowsCurrentItem: false
            onCountChanged: {
                currentIndex = count > 0 ? 0 : -1
                if (count === 0 && activeFocus)
                    entry.focusDefault()
            }
            // Keep the focused card and its ring inside the clip.
            onCurrentIndexChanged: Qt.callLater(keepInView)
            function keepInView() {
                if (Theme.pointerMoved())
                    return
                const item = itemAtIndex(currentIndex)
                if (!item)
                    return
                let target = contentY
                if (item.y - pad < contentY)
                    target = item.y - pad
                else if (item.y + item.height + pad > contentY + height)
                    target = item.y + item.height + pad - height
                contentY = Math.max(-topMargin, target)
            }
            Behavior on contentY { enabled: !list.moving; NumberAnimation { duration: Theme.focusMs; easing.type: Easing.OutCubic } }

            delegate: FocusScope {
                id: cell
                required property var modelData
                required property int index
                width: list.width - 2 * list.pad
                height: tile.height
                AppTile {
                    id: tile
                    focus: true
                    app: Cfg.apps[cell.modelData]
                    index: cell.modelData
                    cardWidth: cell.width
                    cardHeight: Theme.px(170)
                    showLabel: false
                    // On the keyboard, the result Open starts.
                    marked: !list.activeFocus && cell.index === list.currentIndex
                    onActiveFocusChanged: if (activeFocus) list.currentIndex = cell.index
                    onActivated: root.openResult(cell.index)
                    onLibrary: root.openResult(cell.index)
                }
            }

            Keys.onRightPressed: entry.focusDefault()
            Keys.onPressed: (event) => {
                if (Theme.isBack(event.key) || event.key === Qt.Key_Escape) {
                    event.accepted = true
                    root.closeRequested()
                } else if (event.text.length === 1 && /[\w ]/.test(event.text) && !Theme.isSelect(event.key)) {
                    // A physical keyboard types straight into the search.
                    event.accepted = true
                    entry.insert(event.text)
                    entry.focusDefault()
                }
            }
        }
    }
}
