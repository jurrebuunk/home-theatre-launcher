import QtQuick

// A Files app (type "files"): its shares as cards on the picture, then a
// share's gallery or folders, and the viewer over them. Shares that hold
// pictures open on the gallery; X / F opens the folders of any share.
FocusScope {
    id: root
    property var app: null
    property string debugView
    signal closeRequested()

    readonly property var shares: app ? app.shares : []
    property int shareIndex: 0
    readonly property var share: shares.length > 0 ? shares[Math.min(shareIndex, shares.length - 1)] : null
    property string page: "shares"     // shares | gallery | folders
    property string galleryFolder: ""   // gallery of one folder (from the folders)
    property string folderPath: ""      // folder to open in the folders page
    property bool sharesSheet: false
    property bool viewSheet: false

    function key(s) { return root.app && s ? root.app.id + "/" + s.id : "" }
    function statusOf(s) { return Files.status[key(s)] || "checking" }
    readonly property int onlineCount: shares.filter(s => (Files.status, statusOf(s)) === "online").length
    readonly property var covers: share ? (coverRevision, Files.covers(app.id, share.id)) : []
    property int coverRevision: 0

    // Main draws this behind the shares page.
    readonly property string backdrop: page !== "shares" ? ""
                                     : covers.length > 0 ? covers[0]
                                     : Theme.picture(app ? app.backdrop : "")
    readonly property real scrim: Theme.layout.backdrop.scrim

    function checkAll() {
        for (const s of shares)
            Files.check(app.id, s.id)
    }
    Component.onCompleted: {
        checkAll()
        // Screenshots: files-gallery, files-folders, files-viewer, files-menu, files-shares.
        const d = debugView.replace(/^files-?/, "")
        if (d === "gallery" || d === "viewer" || d === "menu")
            openShare(false)
        else if (d === "folders")
            openShare(true)
        if (d === "menu")
            viewSheet = true
        else if (d === "shares")
            sharesSheet = true
        else if (d === "viewer")
            debugViewer.start()
    }
    Timer {
        id: debugViewer
        interval: 2500
        onTriggered: if (pageLoader.item && pageLoader.item.openViewer) pageLoader.item.openViewer(2, false)
    }
    function focusDefault() {
        if (viewer.visible) viewer.forceActiveFocus()
        else if (page === "gallery" && pageLoader.item) pageLoader.item.focusDefault()
        else if (page === "folders" && pageLoader.item) pageLoader.item.focusDefault()
        else cards.forceActiveFocus()
    }
    function openShare(asFolders) {
        if (!share)
            return
        if (statusOf(share) === "offline") {
            Files.check(app.id, share.id)
            return
        }
        galleryFolder = ""
        folderPath = share.path
        page = asFolders || !share.gallery ? "folders" : "gallery"
    }
    function backToShares() {
        coverRevision++
        page = "shares"
        Qt.callLater(focusDefault)
    }

    MouseArea { anchors.fill: parent }

    // ---------------------------------------------------------------- shares
    Item {
        id: sharesPage
        anchors.fill: parent
        visible: root.page === "shares"

        Row {
            id: header
            x: Theme.safeX
            y: Theme.safeY
            height: Theme.px(60)
            spacing: Theme.px(16)
            RoundButton {
                id: back
                onPicture: true
                label: "Back to Home"
                anchors.verticalCenter: parent.verticalCenter
                KeyNavigation.right: statusPill
                Keys.onDownPressed: cards.forceActiveFocus()
                onActivated: root.closeRequested()
            }
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: Theme.safeX
            y: Theme.safeY
            height: Theme.px(60)
            spacing: Theme.px(36)
            Item {
                id: statusPill
                activeFocusOnTab: true
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.px(60)
                width: statusRow.width + Theme.px(48)
                KeyNavigation.left: back
                Keys.onDownPressed: cards.forceActiveFocus()
                Keys.onPressed: (event) => { if (Theme.isSelect(event.key)) { event.accepted = true; root.sharesSheet = true } }
                Rectangle { anchors.fill: parent; radius: height / 2; color: statusPill.activeFocus ? Theme.focusFill : Theme.onPicture }
                FocusFrame { cornerRadius: statusPill.height / 2 }
                Row {
                    id: statusRow
                    anchors.centerIn: parent
                    spacing: Theme.px(12)
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: root.onlineCount < root.shares.length ? "warning-triangle" : "hosts"
                        size: Theme.px(26)
                        tint: statusPill.activeFocus ? Theme.onFocus : Theme.heading
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        font.pixelSize: Theme.px(24)
                        color: statusPill.activeFocus ? Theme.onFocus : Theme.heading
                        text: root.onlineCount === root.shares.length ? (root.shares.length === 1 ? "Online" : "All online")
                                                                   : root.onlineCount + " of " + root.shares.length + " online"
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPositionChanged: Theme.hoverFocus(statusPill)
                    onClicked: root.sharesSheet = true
                }
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                role: "clock"
                text: Clock.text
            }
        }

        Column {
            x: Theme.safeX
            y: Theme.px(236)
            spacing: Theme.px(30)
            Label {
                role: "hero"
                text: root.share ? root.share.label : ""
            }
            HintBar {
                hints: !root.share ? []
                     : root.statusOf(root.share) === "offline" ? [{ a: "select", t: "Try again" }]
                     : root.share.gallery ? [{ a: "select", t: "Gallery" }, { a: "delete", k: "F", t: "Folders" }]
                     : [{ a: "select", t: "Open" }]
            }
        }

        ListView {
            id: cards
            FastWheel {}
            focus: true
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.px(40)
            // The card, room for its ring, and its name below.
            height: Theme.px(20) + Theme.px(225) + Theme.px(16) + Theme.px(40)
            orientation: ListView.Horizontal
            spacing: Theme.px(40)
            leftMargin: Theme.safeX
            rightMargin: Theme.safeX
            clip: false
            model: root.shares
            currentIndex: root.shareIndex
            onCurrentIndexChanged: root.shareIndex = currentIndex
            keyNavigationEnabled: true
            highlightFollowsCurrentItem: false
            boundsBehavior: Flickable.StopAtBounds
            delegate: Item {
                id: card
                required property var modelData
                required property int index
                readonly property bool lit: cards.activeFocus && cards.currentIndex === index
                readonly property string state: (Files.status, root.statusOf(modelData))
                readonly property var thumbs: (root.coverRevision, Files.covers(root.app.id, modelData.id))
                width: Theme.px(400)
                height: cards.height
                Item {
                    id: face
                    y: Theme.px(20)
                    width: parent.width
                    height: Theme.px(225)
                    Rectangle { anchors.fill: parent; radius: Theme.radiusCard; color: card.lit ? Theme.focusFill : Theme.card }
                    Grid {
                        id: mosaic
                        anchors.fill: parent
                        columns: 2
                        spacing: Theme.px(3)
                        visible: false
                        Repeater {
                            model: card.thumbs.length >= 4 ? card.thumbs : []
                            Image {
                                required property string modelData
                                width: (mosaic.width - mosaic.spacing) / 2
                                height: (mosaic.height - mosaic.spacing) / 2
                                source: modelData
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }
                        }
                    }
                    ShaderlessRoundedImage {
                        anchors.fill: parent
                        image: mosaic
                        visible: card.thumbs.length >= 4
                    }
                    Icon {
                        visible: card.thumbs.length < 4
                        anchors.centerIn: parent
                        name: "folder"
                        size: Theme.px(96)
                        tint: card.lit ? Theme.onFocus : Theme.accent
                    }
                    Rectangle {
                        visible: card.state === "offline"
                        anchors.fill: parent
                        radius: Theme.radiusCard
                        color: Qt.rgba(0.106, 0.094, 0.094, 0.6)
                        Row {
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            anchors.margins: Theme.px(22)
                            spacing: Theme.px(10)
                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "warning-triangle"; size: Theme.px(26); tint: Theme.warning }
                            Label { anchors.verticalCenter: parent.verticalCenter; font.pixelSize: Theme.px(26); font.weight: Font.DemiBold; color: Theme.warning; text: "Offline" }
                        }
                    }
                    FocusFrame { shown: card.lit }
                }
                Label {
                    anchors.top: face.bottom
                    anchors.topMargin: Theme.px(16)
                    width: face.width
                    elide: Text.ElideRight
                    font.pixelSize: Theme.px(26)
                    font.weight: Font.DemiBold
                    color: card.lit ? Theme.heading : Theme.text
                    text: card.modelData.label
                }
                MouseArea {
                    anchors.fill: face
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPositionChanged: if (Theme.pointerMoved()) { cards.currentIndex = card.index; cards.forceActiveFocus() }
                    onClicked: { cards.currentIndex = card.index; cards.forceActiveFocus(); root.openShare(false) }
                }
            }
            Keys.onUpPressed: back.forceActiveFocus()
            Keys.onPressed: (event) => {
                if (Theme.isSelect(event.key)) {
                    event.accepted = true
                    root.openShare(false)
                } else if (Theme.isDelete(event.key) || event.key === Qt.Key_F) {
                    event.accepted = true
                    root.openShare(true)
                }
            }
        }
    }

    // ---------------------------------------------------------------- gallery / folders
    Loader {
        id: pageLoader
        anchors.fill: parent
        active: root.page !== "shares"
        sourceComponent: root.page === "gallery" ? galleryComponent : foldersComponent
        onLoaded: Qt.callLater(() => item.focusDefault())
    }
    Component {
        id: galleryComponent
        FilesGallery {
            app: root.app
            share: root.share
            folder: root.galleryFolder
            hold: viewer.visible
            onBackRequested: {
                if (root.galleryFolder !== "") { root.folderPath = root.galleryFolder; root.page = "folders" }
                else root.backToShares()
            }
            onOpenFolders: { root.folderPath = root.galleryFolder !== "" ? root.galleryFolder : root.share.path; root.page = "folders" }
            onOpenMenu: root.viewSheet = true
            onOpenViewer: (index, slideshow) => {
                viewer.count = Qt.binding(() => model.itemCount)
                viewer.itemAt = (i) => model.item(i)
                viewer.where = ""
                viewer.start(index, slideshow)
            }
            Connections {
                target: viewer
                function onIndexChanged() { if (viewer.visible && root.page === "gallery") pageLoader.item.select(viewer.index) }
            }
            // Re-sorted while the viewer is open (dates came in): keep its picture.
            onLayoutMoved: {
                if (!viewer.visible || viewer.currentPath === "")
                    return
                const i = model.indexOf(viewer.currentPath)
                viewer.itemAt = (n) => model.item(n)
                if (i >= 0)
                    viewer.index = i
            }
        }
    }
    Component {
        id: foldersComponent
        FilesFolders {
            app: root.app
            share: root.share
            path: root.folderPath !== "" ? root.folderPath : root.share.path
            onBackRequested: root.share.gallery && root.galleryFolder === "" ? (root.page = "gallery") : root.backToShares()
            onOpenGallery: (folder) => { root.galleryFolder = folder; root.page = "gallery" }
            onOpenViewer: (items, index) => {
                viewer.count = items.length
                viewer.itemAt = (i) => items[i]
                viewer.where = path.split("/").pop()
                viewer.start(index, false)
            }
        }
    }

    PhotoViewer {
        id: viewer
        anchors.fill: parent
        appId: root.app ? root.app.id : ""
        onClosed: Qt.callLater(root.focusDefault)
        onShowInFolder: (p) => {
            root.folderPath = p.substring(0, p.lastIndexOf("/"))
            if (root.page === "folders" && pageLoader.item) pageLoader.item.open(root.folderPath)
            root.page = "folders"
        }
    }

    // ---------------------------------------------------------------- sheets
    Sheet {
        id: sharesSheetView
        visible: root.sharesSheet
        title: "Shares"
        onBackRequested: { root.sharesSheet = false; statusPill.forceActiveFocus() }
        onVisibleChanged: if (visible) Qt.callLater(() => shareRows.itemAt(0) && shareRows.itemAt(0).forceActiveFocus())
        Column {
            width: parent.width
            spacing: Theme.px(14)
            Repeater {
                id: shareRows
                model: root.shares
                OverlayButton {
                    required property var modelData
                    required property int index
                    width: parent.width
                    text: modelData.label
                    readonly property string st: (Files.status, root.statusOf(modelData))
                    value: st === "online" ? "Online" : st === "offline" ? "Offline" : "Checking…"
                    valueIcon: st === "online" ? "check" : st === "offline" ? "warning-triangle" : ""
                    valueColor: st === "offline" ? Theme.warning : Theme.accent
                    KeyNavigation.up: index > 0 ? shareRows.itemAt(index - 1) : null
                    KeyNavigation.down: index < shareRows.count - 1 ? shareRows.itemAt(index + 1) : null
                    onActivated: Files.check(root.app.id, modelData.id)
                }
            }
        }
    }
    Sheet {
        id: viewSheetView
        visible: root.viewSheet
        title: "View"
        sheetWidth: Theme.px(720)
        readonly property var v: (root.viewSheet, Prefs.filesView(root.key(root.share)))
        function set(k, val) {
            const v = Object.assign({}, Prefs.filesView(root.key(root.share)))
            v[k] = val
            Prefs.setFilesView(root.key(root.share), v)
            if (pageLoader.item && pageLoader.item.applyView)
                pageLoader.item.applyView(v)
            vRevision++
        }
        property int vRevision: 0
        readonly property var cur: (vRevision, Prefs.filesView(root.key(root.share)))
        onBackRequested: { root.viewSheet = false; Qt.callLater(root.focusDefault) }
        onVisibleChanged: if (visible) Qt.callLater(() => groupRows.itemAt(0).focusOption())
        Column {
            id: viewColumn
            width: parent.width
            spacing: Theme.px(8)
            readonly property var options: [
                { k: "groupBy", v: "year", t: "Year", head: "Group by" }, { k: "groupBy", v: "month", t: "Month" },
                { k: "groupBy", v: "day", t: "Day" }, { k: "groupBy", v: "event", t: "Event" },
                { k: "newestFirst", v: true, t: "Newest first", head: "Order" }, { k: "newestFirst", v: false, t: "Oldest first" },
                { k: "videos", v: true, t: "Pictures and videos", head: "Show" }, { k: "videos", v: false, t: "Pictures only" }
            ]
            Repeater {
                id: groupRows
                model: viewColumn.options
                Column {
                    required property var modelData
                    required property int index
                    width: viewColumn.width
                    spacing: Theme.px(8)
                    function focusOption() { option.forceActiveFocus() }
                    Label {
                        visible: !!parent.modelData.head
                        topPadding: parent.index > 0 ? Theme.px(10) : 0
                        font.pixelSize: Theme.px(26)
                        font.weight: Font.DemiBold
                        color: Theme.heading
                        text: parent.modelData.head || ""
                    }
                    OverlayButton {
                        id: option
                        width: parent.width
                        rowHeight: Theme.px(62)
                        text: parent.modelData.t
                        readonly property var cur: viewSheetView.cur[parent.modelData.k]
                        readonly property var current: cur === undefined ? (parent.modelData.k === "groupBy" ? "month" : true) : cur
                        valueIcon: current === parent.modelData.v ? "check" : ""
                        Keys.onUpPressed: if (parent.index > 0) groupRows.itemAt(parent.index - 1).focusOption()
                        Keys.onDownPressed: if (parent.index < groupRows.count - 1) groupRows.itemAt(parent.index + 1).focusOption()
                        onActivated: viewSheetView.set(parent.modelData.k, parent.modelData.v)
                    }
                }
            }
        }
    }

    Keys.onPressed: (event) => {
        if (Theme.isBack(event.key) && root.page === "shares") {
            event.accepted = true
            root.closeRequested()
        }
    }
}
