import QtQuick

// One row of box art at the bottom of a library, under a "Library" heading.
// The list scrolls so the focused card stays in view.
FocusScope {
    id: root
    property alias model: list.model
    property alias currentIndex: list.currentIndex
    property alias count: list.count
    property string heading: "Library"
    signal played(int index)
    signal upPressed()

    height: headingLabel.height + Theme.px(22) + list.height
    Label {
        id: headingLabel
        x: Theme.safeX
        font.pixelSize: Theme.px(28)
        font.weight: Font.DemiBold
        text: root.heading
    }
    ListView {
        FastWheel {}
        id: list
        focus: true
        anchors.top: headingLabel.bottom
        anchors.topMargin: Theme.px(22)
        anchors.left: parent.left
        anchors.right: parent.right
        // Room above for the lifted card and below for its name.
        height: Theme.px(Theme.layout.boxArt.height) * Theme.focusScale + Theme.px(18 + 34) + Theme.px(4)
        orientation: ListView.Horizontal
        spacing: Theme.px(Theme.layout.boxArt.gap)
        leftMargin: Theme.safeX
        rightMargin: Theme.safeX
        clip: false
        interactive: true
        keyNavigationEnabled: true
        highlightFollowsCurrentItem: false
        boundsBehavior: Flickable.StopAtBounds
        // Scroll only as far as needed to keep the focused card (and one
        // neighbour) inside the safe area.
        readonly property real step: Theme.px(Theme.layout.boxArt.width + Theme.layout.boxArt.gap)
        onCurrentIndexChanged: Qt.callLater(keepInView)
        onWidthChanged: Qt.callLater(keepInView)
        function keepInView() {
            if (currentIndex < 0 || width <= 0 || Theme.pointerMoved())
                return // the mouse moved focus: drag or wheel the row instead
            const cardX = currentIndex * step
            const visX = cardX - contentX
            const maxVis = width - Theme.safeX - 2 * step
            let target = contentX
            if (visX < Theme.safeX)
                target = cardX - Theme.safeX
            else if (visX > maxVis)
                target = cardX - maxVis
            target = Math.max(-leftMargin, Math.min(target, Math.max(-leftMargin, contentWidth - width + rightMargin)))
            if (Math.abs(target - contentX) > 0.5) {
                scroll.to = target
                scroll.restart()
            }
        }
        NumberAnimation { id: scroll; target: list; property: "contentX"; duration: Theme.focusMs; easing.type: Easing.OutCubic }
        delegate: Item {
            id: cell
            required property int index
            required property var model
            width: Theme.px(Theme.layout.boxArt.width)
            height: list.height
            z: ListView.isCurrentItem ? 2 : 0
            BoxArtTile {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.px(4)
                name: cell.model.name
                art: cell.model.art || ""
                running: !!cell.model.running
                focused: list.activeFocus && cell.ListView.isCurrentItem
                rowFocused: list.activeFocus
                onHovered: {
                    list.currentIndex = cell.index
                    list.forceActiveFocus()
                }
                onActivated: {
                    list.currentIndex = cell.index
                    list.forceActiveFocus()
                    root.played(cell.index)
                }
            }
        }
        Keys.onUpPressed: root.upPressed()
        Keys.onPressed: (event) => {
            if (Theme.isSelect(event.key) && currentIndex >= 0) {
                event.accepted = true
                root.played(currentIndex)
            }
        }
    }
}
