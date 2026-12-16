import QtQuick

// Search: the on-screen keyboard in a sheet on the right, the apps that
// match on the left, updated while typing. Open (Menu) or A on a result
// opens it; Left from the keyboard's first column moves to the results,
// Right goes back. Back closes.
FocusScope {
    id: root
    property string initialText
    signal closeRequested()
    signal openApp(int index)

    readonly property string backdrop: ""
    function focusDefault() { entry.focusDefault() }

    // Every word must start a word of the label, or appear in the label,
    // description or type; label prefixes rank first.
    function matches(q) {
        const words = q.toLowerCase().split(/\s+/).filter(w => w !== "")
        const out = []
        for (let i = 0; i < Cfg.apps.length; ++i) {
            const a = Cfg.apps[i]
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
        onLeftEdge: if (root.results.length > 0) {
            list.currentIndex = Math.min(1, root.results.length - 1)
            list.forceActiveFocus()
        }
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
            text: entry.text === "" ? "All apps" : "Results"
        }
        // Two columns of short app cards; the margins leave room for the
        // lifted card and its focus ring inside the clip.
        GridView {
            id: list
            readonly property real pad: Theme.px(28)
            readonly property real gap: Theme.px(28)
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
            cellWidth: Math.floor((width - 2 * pad) / 2)
            cellHeight: cardHeight + Theme.px(14) + Theme.px(32) + gap
            readonly property real cardWidth: cellWidth - gap
            readonly property real cardHeight: Math.round(cardWidth * 0.42)
            model: root.results
            clip: true
            interactive: false
            keyNavigationEnabled: true
            highlightFollowsCurrentItem: false
            onCountChanged: currentIndex = count > 0 ? 0 : -1
            onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, GridView.Contain)

            delegate: FocusScope {
                id: cell
                required property var modelData
                required property int index
                width: list.cellWidth
                height: list.cellHeight
                z: tile.activeFocus ? 2 : 0
                AppTile {
                    id: tile
                    focus: true
                    app: Cfg.apps[cell.modelData]
                    index: cell.modelData
                    cardWidth: list.cardWidth
                    cardHeight: list.cardHeight
                    labelSize: Theme.px(24)
                    labelGap: Theme.px(14)
                    scaleOrigin: Item.Center
                    // Without focus on the grid, the first result is what Open starts.
                    marked: !list.activeFocus && cell.index === 0
                    onActiveFocusChanged: if (activeFocus) list.currentIndex = cell.index
                    onActivated: root.openResult(cell.index)
                    onLibrary: root.openResult(cell.index)
                }
            }

            Keys.onRightPressed: (event) => {
                if (currentIndex % 2 === 1 || currentIndex === count - 1)
                    entry.focusDefault()
                else
                    moveCurrentIndexRight()
            }
            Keys.onPressed: (event) => {
                if (Theme.isBack(event.key) || event.key === Qt.Key_Escape) {
                    event.accepted = true
                    entry.focusDefault()
                }
            }
        }
    }
}
