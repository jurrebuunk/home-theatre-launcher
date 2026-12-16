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
            text: entry.text === "" ? "All apps" : "Results"
        }
        ListView {
            id: list
            anchors.top: heading.bottom
            anchors.topMargin: Theme.px(28)
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            model: root.results
            spacing: Theme.px(12)
            clip: true
            interactive: false
            keyNavigationEnabled: true
            highlightFollowsCurrentItem: false
            onCountChanged: currentIndex = count > 0 ? 0 : -1
            onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)

            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property var app: Cfg.apps[modelData]
                readonly property bool lit: list.activeFocus && ListView.isCurrentItem
                // Without focus on the list, the first result is what Open opens.
                readonly property bool first: !list.activeFocus && index === 0
                width: list.width
                height: Theme.px(96)

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radiusCard
                    color: row.lit ? Theme.focusFill : Theme.raised
                    border.color: Theme.accent
                    border.width: row.first ? Theme.line(2) : 0
                }
                FocusFrame { shown: row.lit }
                Icon {
                    id: icon
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.px(26)
                    anchors.verticalCenter: parent.verticalCenter
                    isApp: true
                    appPath: row.app.icon
                    size: Theme.px(44)
                    boxWidth: Theme.px(84)
                    tint: row.lit ? Theme.onFocus : Theme.accent
                }
                Column {
                    anchors.left: icon.right
                    anchors.leftMargin: Theme.px(22)
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.px(26)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(4)
                    Label {
                        width: parent.width
                        font.pixelSize: Theme.px(28)
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        color: row.lit ? Theme.onFocus : Theme.heading
                        text: row.app.label
                    }
                    Label {
                        width: parent.width
                        visible: text !== ""
                        role: "body"
                        font.pixelSize: Theme.px(22)
                        elide: Text.ElideRight
                        color: row.lit ? Theme.onFocus : Theme.muted
                        text: row.app.description || ""
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.openResult(row.index)
                }
            }

            Keys.onRightPressed: entry.focusDefault()
            Keys.onPressed: (event) => {
                if (Theme.isSelect(event.key)) {
                    event.accepted = true
                    root.openResult(currentIndex)
                } else if (Theme.isBack(event.key) || event.key === Qt.Key_Escape) {
                    event.accepted = true
                    entry.focusDefault()
                }
            }
        }
    }
}
