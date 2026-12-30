import QtQuick

// A share's folders: the tree on the left (the path to the open folder
// unfolded), the open folder's contents on the right. Folders, then pictures
// and videos, then other files (greyed out, they do not open; left out with
// the share's onlyMedia). A opens,
// X / G shows the gallery of this folder, Back goes up.
FocusScope {
    id: root
    property var app: null
    property var share: null
    property string path: share ? share.path : ""
    signal backRequested()
    signal openViewer(var items, int index)
    signal openGallery(string folder)

    property var children: ({})      // folder path → [folders]
    property var entries: []          // the open folder
    property int request: -1
    property bool failed: false
    readonly property int focusable: entries.filter(e => e.kind !== "other").length
    readonly property var media: entries.filter(e => e.kind === "image" || e.kind === "video")

    function focusDefault() { (grid.count > 0 && focusable > 0 ? grid : tree).forceActiveFocus() }
    function open(p) {
        path = p
        entries = []
        failed = false
        request = Files.list(p)
        grid.currentIndex = 0
    }
    function up() {
        if (!share || path === share.path || path.length <= share.path.length) {
            root.backRequested()
            return
        }
        open(path.substring(0, path.lastIndexOf("/")))
    }
    Component.onCompleted: { if (share) { Files.list(share.path); open(path) } }
    Connections {
        target: Files
        function onListed(request, path, list, ok) {
            // At the share's top, only the folders it names (browse), if any.
            const top = root.share && path === root.share.path && (root.share.browse || []).length > 0
            if (top)
                list = list.filter(e => e.kind === "folder" && root.share.browse.indexOf(e.name) >= 0)
            const folders = list.filter(e => e.kind === "folder")
            const c = Object.assign({}, root.children)
            c[path] = folders
            root.children = c
            if (request === root.request) {
                root.entries = root.share && root.share.onlyMedia ? list.filter(e => e.kind !== "other") : list
                root.failed = !ok
            }
            // Unfold the path to the open folder.
            if (root.share && root.path.startsWith(path + "/")) {
                const next = root.path.substring(0, root.path.indexOf("/", path.length + 1) < 0
                                                 ? root.path.length : root.path.indexOf("/", path.length + 1))
                if (!(next in root.children))
                    Files.list(next)
            }
        }
    }
    // The tree: every folder of the share root, and inside each folder on the
    // way to the open one its own folders.
    readonly property var nodes: {
        const out = []
        const walk = (p, depth) => {
            for (const f of (children[p] || [])) {
                out.push({ name: f.name, path: f.path, depth: depth })
                if ((path === f.path || path.startsWith(f.path + "/")) && depth < 8)
                    walk(f.path, depth + 1)
            }
        }
        if (share)
            walk(share.path, 0)
        return out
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
            Keys.onDownPressed: tree.forceActiveFocus()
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
                text: root.share ? root.share.label : ""
            }
        }
        HintBar {
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: Theme.px(28)
            hints: [{ a: "select", t: "Open" }, { a: "delete", k: "G", t: "Gallery of this folder" }, { a: "back", t: "Up" }]
        }
    }
    Label {
        anchors.right: parent.right
        anchors.rightMargin: Theme.safeX
        anchors.verticalCenter: header.verticalCenter
        role: "clock"
        text: Clock.text
    }

    Rectangle {
        id: treeBox
        x: Theme.safeX
        y: Theme.px(154)
        width: Theme.px(560)
        height: parent.height - y - Theme.px(56)
        radius: Theme.px(28)
        color: Theme.card
        ListView {
            id: tree
            FastWheel {}
            anchors.fill: parent
            anchors.margins: Theme.px(20)
            clip: true
            model: root.nodes
            spacing: Theme.px(4)
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: root.nodes.findIndex(n => n.path === root.path)
            onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
            delegate: Item {
                id: node
                required property var modelData
                required property int index
                width: tree.width
                height: Theme.px(56)
                readonly property bool open: modelData.path === root.path
                readonly property bool lit: tree.activeFocus && open
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.px(16)
                    color: node.lit ? Theme.focusFill : node.open ? Theme.lineColor : "transparent"
                }
                Row {
                    x: Theme.px(16 + node.modelData.depth * 34)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(12)
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "folder"
                        size: Theme.px(28)
                        tint: node.lit ? Theme.onFocus : node.open ? Theme.heading : Theme.accent
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: tree.width - Theme.px(16 + node.modelData.depth * 34 + 60)
                        elide: Text.ElideRight
                        font.pixelSize: Theme.px(25)
                        font.weight: node.open ? Font.DemiBold : Font.Normal
                        color: node.lit ? Theme.onFocus : node.open ? Theme.heading : Theme.text
                        text: node.modelData.name
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { root.open(node.modelData.path); tree.forceActiveFocus() }
                }
            }
            // Moving through the tree opens each folder.
            Keys.onUpPressed: {
                const i = root.nodes.findIndex(n => n.path === root.path)
                if (i > 0) root.open(root.nodes[i - 1].path)
                else back.forceActiveFocus()
            }
            Keys.onDownPressed: {
                const i = root.nodes.findIndex(n => n.path === root.path)
                if (i < root.nodes.length - 1) root.open(root.nodes[i + 1].path)
            }
            Keys.onRightPressed: if (root.focusable > 0) grid.forceActiveFocus()
            Keys.onPressed: (event) => {
                if (Theme.isSelect(event.key) && root.focusable > 0) {
                    event.accepted = true
                    grid.forceActiveFocus()
                }
            }
        }
    }

    Label {
        id: title
        anchors.left: treeBox.right
        anchors.leftMargin: Theme.px(40)
        anchors.right: parent.right
        anchors.rightMargin: Theme.safeX
        y: treeBox.y
        elide: Text.ElideRight
        role: "title"
        text: root.share && root.path === root.share.path ? root.share.label : root.path.split("/").pop()
    }
    GridView {
        id: grid
        FastWheel {}
        anchors.left: title.left
        anchors.right: title.right
        anchors.top: title.bottom
        anchors.topMargin: Theme.px(24)
        anchors.bottom: parent.bottom
        anchors.leftMargin: -Theme.px(8)
        clip: true
        model: root.entries
        cellWidth: width / 4
        cellHeight: (cellWidth - Theme.px(16)) * 2 / 3 + Theme.px(56)
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        topMargin: Theme.px(10)
        delegate: Item {
            id: cellItem
            required property var modelData
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight
            MediaTile {
                x: Theme.px(8)
                width: grid.cellWidth - Theme.px(16)
                entry: cellItem.modelData
                showName: true
                focused: grid.activeFocus && grid.currentIndex === cellItem.index
                onHovered: { grid.currentIndex = cellItem.index; grid.forceActiveFocus() }
                onActivated: { grid.currentIndex = cellItem.index; grid.forceActiveFocus(); root.activate(cellItem.index) }
            }
        }
        Label {
            visible: grid.count === 0
            role: "body"
            color: Theme.muted
            text: root.failed ? "This folder can't be read right now." : root.request >= 0 && root.entries.length === 0 ? "" : "Empty folder"
        }
        function move(to) {
            if (to < 0 || to >= root.focusable)
                return false
            currentIndex = to
            positionViewAtIndex(to, GridView.Contain)
            return true
        }
        Keys.onPressed: (event) => {
            const k = event.key
            if (k === Qt.Key_Right) { event.accepted = true; move(currentIndex + 1) }
            else if (k === Qt.Key_Left) {
                event.accepted = true
                if (currentIndex % 4 === 0) tree.forceActiveFocus()
                else move(currentIndex - 1)
            }
            else if (k === Qt.Key_Down) { event.accepted = true; if (!move(currentIndex + 4)) move(root.focusable - 1) }
            else if (k === Qt.Key_Up) { event.accepted = true; if (!move(currentIndex - 4)) back.forceActiveFocus() }
            else if (Theme.isSelect(k)) { event.accepted = true; root.activate(currentIndex) }
        }
    }
    function activate(i) {
        const e = entries[i]
        if (!e)
            return
        if (e.kind === "folder")
            open(e.path)
        else if (e.kind === "image" || e.kind === "video")
            root.openViewer(media, media.findIndex(m => m.path === e.path))
    }
    Keys.onPressed: (event) => {
        if (Theme.isBack(event.key)) {
            event.accepted = true
            root.up()
        } else if (Theme.isDelete(event.key) || event.key === Qt.Key_G) {
            event.accepted = true
            root.openGallery(root.path)
        }
    }
}
