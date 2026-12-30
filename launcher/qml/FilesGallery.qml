import QtQuick
import HomeTheatre.Files

// A share's gallery: time sections on a rail at the left, the pictures in
// rows of five on the right. A opens the viewer, Y / S starts a slideshow,
// X / F opens the folders, Menu the View sheet.
FocusScope {
    id: root
    property var app: null
    property var share: null
    property string folder: ""
    property bool hold: false            // the viewer is open: keep the order          // a folder's own gallery ("Gallery of this folder")
    property alias model: gallery
    property int current: 0              // flat index of the focused picture
    property string currentPath: ""
    onCurrentChanged: { const e = gallery.item(current); if (e.path) currentPath = e.path }
    signal layoutMoved()
    signal backRequested()
    signal openViewer(int index, bool slideshow)
    signal openFolders()
    signal openMenu()

    readonly property string viewKey: app && share ? app.id + "/" + share.id : ""
    readonly property var view: (Prefs.filesView(viewKey) || {})

    GalleryModel {
        id: gallery
        appId: root.app ? root.app.id : ""
        shareId: root.share ? root.share.id : ""
        folder: root.folder
        hold: root.hold
        columns: 5
        groupBy: root.view.groupBy || "month"
        newestFirst: root.view.newestFirst !== false
        videos: root.view.videos !== false
        // The order changes when the dates inside files come in: stay on the same picture.
        onLayoutChanged: {
            const i = root.currentPath !== "" ? indexOf(root.currentPath) : -1
            root.current = i >= 0 ? i : Math.max(0, Math.min(root.current, itemCount - 1))
            root.layoutMoved()
        }
    }
    function applyView(v) { gallery.groupBy = v.groupBy || "month"; gallery.newestFirst = v.newestFirst !== false; gallery.videos = v.videos !== false }
    function focusDefault() { grid.forceActiveFocus() }
    function select(i) {
        if (i < 0 || i >= gallery.itemCount)
            return
        current = i
        grid.reveal()
    }

    Rectangle { anchors.fill: parent; color: Theme.bg }
    MouseArea { anchors.fill: parent }

    Row {
        id: header
        x: Theme.safeX
        y: Theme.safeY
        height: Theme.px(60)
        spacing: Theme.px(16)
        RoundButton {
            id: back
            label: "Back"
            anchors.verticalCenter: parent.verticalCenter
            onActivated: root.backRequested()
            Keys.onDownPressed: grid.forceActiveFocus()
            Keys.onRightPressed: grid.forceActiveFocus()
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            height: Theme.px(60)
            width: shareLabel.implicitWidth + Theme.px(52)
            radius: height / 2
            color: Theme.raised
            Label {
                id: shareLabel
                anchors.centerIn: parent
                font.pixelSize: Theme.px(26)
                color: Theme.heading
                text: root.folder !== "" ? root.folder.split("/").pop() : (root.share ? root.share.label : "")
            }
        }
        HintBar {
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: Theme.px(28)
            hints: [{ a: "select", t: "Open" }, { a: "alt", k: "S", t: "Slideshow" },
                    { a: "delete", k: "F", t: "Folders" }, { a: "menu", t: "View" }]
        }
    }
    Label {
        anchors.right: parent.right
        anchors.rightMargin: Theme.safeX
        anchors.verticalCenter: header.verticalCenter
        role: "clock"
        text: Clock.text
    }

    // Time sections: the one with the focused picture is lit; A jumps there.
    ListView {
        id: rail
        FastWheel {}
        x: Theme.safeX
        y: Theme.px(170)
        width: Theme.px(290)
        height: parent.height - y
        clip: true
        model: gallery.sections
        spacing: Theme.px(4)
        boundsBehavior: Flickable.StopAtBounds
        readonly property int litSection: gallery.itemCount > 0 ? (gallery.item(root.current).section || 0) : -1
        onLitSectionChanged: if (!activeFocus && litSection >= 0) positionViewAtIndex(litSection, ListView.Contain)
        delegate: Item {
            id: railItem
            required property var modelData
            required property int index
            width: rail.width
            height: Theme.px(54)
            readonly property bool lit: rail.activeFocus ? rail.currentIndex === index : rail.litSection === index
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: rail.activeFocus && railItem.lit ? Theme.focusFill : railItem.lit ? Theme.raised : "transparent"
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                x: Theme.px(20)
                width: parent.width - Theme.px(40)
                elide: Text.ElideRight
                font.pixelSize: Theme.px(25)
                font.weight: railItem.lit ? Font.DemiBold : Font.Normal
                color: rail.activeFocus && railItem.lit ? Theme.onFocus : railItem.lit ? Theme.heading : Theme.text
                text: railItem.modelData.title
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { root.select(gallery.firstOf(railItem.index)); grid.forceActiveFocus() }
            }
        }
        onActiveFocusChanged: if (activeFocus) currentIndex = Math.max(0, litSection)
        Keys.onRightPressed: grid.forceActiveFocus()
        Keys.onUpPressed: (event) => { if (currentIndex > 0) currentIndex--; else back.forceActiveFocus() }
        Keys.onDownPressed: if (currentIndex < count - 1) currentIndex++
        Keys.onPressed: (event) => {
            if (Theme.isSelect(event.key)) {
                event.accepted = true
                root.select(gallery.firstOf(currentIndex))
                grid.forceActiveFocus()
            }
        }
    }

    ListView {
        id: grid
        FastWheel {}
        focus: true
        anchors.left: rail.right
        anchors.leftMargin: Theme.px(56) - pad
        anchors.right: parent.right
        anchors.rightMargin: Theme.safeX - pad
        y: rail.y
        height: parent.height - y
        clip: true
        model: gallery
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: Theme.px(1200)
        // Room around the tiles for the focused one's lift and ring.
        readonly property real pad: Theme.px(20)
        topMargin: pad
        bottomMargin: pad
        readonly property real gap: Theme.px(16)
        readonly property real cell: (width - 2 * pad - 4 * gap) / 5
        // Keep the focused row in view, gliding.
        function reveal() {
            const r = gallery.rowOf(root.current)
            if (r < 0)
                return
            const from = contentY
            // The row above first: a section's first row brings its heading along.
            positionViewAtIndex(Math.max(0, r - 1), ListView.Contain)
            positionViewAtIndex(r, ListView.Contain)
            const to = contentY
            contentY = from
            glide.to = to
            glide.restart()
        }
        NumberAnimation { id: glide; target: grid; property: "contentY"; duration: Theme.focusMs; easing.type: Easing.OutCubic }
        delegate: Item {
            id: row
            required property bool header
            required property string title
            required property string sub
            required property var items
            required property int index
            width: grid.width
            height: header ? Theme.px(index === 0 ? 64 : 96) : grid.cell * 2 / 3 + grid.gap
            Label {
                visible: row.header
                x: grid.pad
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.px(16)
                textFormat: Text.StyledText
                font.pixelSize: Theme.px(38)
                font.weight: Font.DemiBold
                color: Theme.heading
                text: row.title + (row.sub !== "" ? "<font color=\"" + Theme.muted + "\">" + row.sub + "</font>" : "")
            }
            Row {
                visible: !row.header
                x: grid.pad
                spacing: grid.gap
                Repeater {
                    model: row.header ? [] : row.items
                    MediaTile {
                        required property var modelData
                        width: grid.cell
                        entry: modelData
                        focused: grid.activeFocus && modelData.index === root.current
                        onHovered: { root.current = modelData.index; grid.forceActiveFocus() }
                        onActivated: { root.current = modelData.index; grid.forceActiveFocus(); root.openViewer(modelData.index, false) }
                    }
                }
            }
        }
        Label {
            visible: gallery.itemCount === 0
            x: grid.pad
            y: Theme.px(40)
            role: "body"
            color: Theme.muted
            text: gallery.loading ? "Looking for pictures…" : "No pictures here"
        }
        Keys.onPressed: (event) => {
            const k = event.key
            if (k === Qt.Key_Right) {
                event.accepted = true
                root.select(Math.min(gallery.itemCount - 1, root.current + 1))
            } else if (k === Qt.Key_Left) {
                event.accepted = true
                // The first column goes to the rail.
                if (isRowStart(root.current))
                    rail.forceActiveFocus()
                else
                    root.select(root.current - 1)
            } else if (k === Qt.Key_Down) {
                event.accepted = true
                root.select(gallery.step(root.current, 1))
            } else if (k === Qt.Key_Up) {
                event.accepted = true
                const up = gallery.step(root.current, -1)
                if (up === root.current)
                    back.forceActiveFocus()
                else
                    root.select(up)
            } else if (Theme.isSelect(k)) {
                event.accepted = true
                if (gallery.itemCount > 0)
                    root.openViewer(root.current, false)
            } else if (Theme.isAlt(k) || k === Qt.Key_S) {
                event.accepted = true
                if (gallery.itemCount > 0)
                    root.openViewer(root.current, true)
            } else if (Theme.isDelete(k) || k === Qt.Key_F) {
                event.accepted = true
                root.openFolders()
            } else if (k === Qt.Key_Menu) {
                event.accepted = true
                root.openMenu()
            }
        }
        function isRowStart(i) {
            return i <= 0 || gallery.rowOf(i - 1) !== gallery.rowOf(i)
        }
    }
    Keys.onPressed: (event) => {
        if (Theme.isBack(event.key)) {
            event.accepted = true
            root.backRequested()
        }
    }
}
