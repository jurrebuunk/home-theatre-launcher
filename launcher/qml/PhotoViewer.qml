import QtQuick
import QtMultimedia

// Full screen viewer for pictures and videos. Live Photos (and motion
// photos) play once when opened; A plays them again. A on a video plays it
// full screen in the app's player (mpv: GPU decoding, buffered for network
// shares). Y / I shows the info sheet, X / S the slideshow; A on a picture
// hides the bars. The pictures either side load ahead.
FocusScope {
    id: root
    // Where the pictures come from: count and item(i) → {path, kind, live, video, motion, title, sectionTitle}.
    property string appId: ""
    // The file on screen, kept when the list behind it is re-sorted.
    property string currentPath: ""
    property int count: 0
    property var itemAt: function (i) { return ({}) }
    property string where: ""
    property int index: 0
    property bool slideshow: false
    property bool chrome: true
    property bool info: false
    signal closed()
    signal showInFolder(string path)

    readonly property var entry: count > 0 ? itemAt(index) : ({})
    readonly property bool isVideo: entry.kind === "video"
    readonly property bool isLive: !!entry.live
    property string liveUrl: ""
    property var details: ({})

    function start(i, show) {
        index = Math.max(0, Math.min(count - 1, i))
        slideshow = !!show
        chrome = !slideshow
        info = false
        visible = true
        forceActiveFocus()
        load()
    }
    function close() {
        player.stop()
        slideshow = false
        info = false
        visible = false
        root.closed()
    }
    function go(step) {
        if (count === 0)
            return
        const next = index + step
        if (next < 0 || next >= count)
            return
        index = next
        load()
    }
    function load() {
        player.stop()
        player.source = ""
        liveUrl = ""
        details = ({})
        const e = entry
        if (!e.path)
            return
        currentPath = e.path
        Files.describe(e.path)
        if (e.live) {
            if (e.motion)
                Files.prepareMotion(e.path)
            else if (e.video)
                playLive(Files.fileUrl(e.video))
        }
        if (slideshow)
            slideTimer.restart() // the next picture gets its full time
    }
    function playVideo() {
        const e = entry
        if (e.path && appId !== "")
            Life.play(appId, e.path, e.path.split("/").pop())
    }
    function playLive(url) {
        liveUrl = url
        player.source = url
        player.play()
    }
    Connections {
        target: Files
        function onMotionReady(path, url) { if (path === root.entry.path && url !== "") root.playLive(url) }
        function onDescribed(path, d) { if (path === root.entry.path) root.details = d }
    }

    visible: false
    Rectangle { anchors.fill: parent; color: "black" }
    MouseArea { anchors.fill: parent; onClicked: root.chrome = !root.chrome }

    Image {
        id: still
        anchors.fill: parent
        source: root.visible && root.entry.path && !root.isVideo ? Files.photo(root.entry.path) : ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        sourceSize: Qt.size(1920, 1080)
        // The thumbnail until the full picture is there.
        Image {
            anchors.fill: parent
            visible: still.status !== Image.Ready
            source: root.visible && root.entry.path ? Files.thumb(root.entry.path) : ""
            fillMode: Image.PreserveAspectFit
            asynchronous: true
        }
    }
    // The pictures either side, so stepping through is instant.
    Repeater {
        model: root.visible && root.count > 1 ? [root.index - 1, root.index + 1] : []
        Image {
            required property int modelData
            readonly property var e: modelData >= 0 && modelData < root.count ? root.itemAt(modelData) : ({})
            visible: false
            source: e.path && e.kind !== "video" ? Files.photo(e.path) : ""
            asynchronous: true
            sourceSize: Qt.size(1920, 1080)
        }
    }
    MediaPlayer {
        id: player
        videoOutput: video
        audioOutput: AudioOutput {}
        onMediaStatusChanged: {
            if (mediaStatus === MediaPlayer.EndOfMedia)
                root.liveUrl = "" // back to the still
        }
    }
    VideoOutput {
        id: video
        anchors.fill: parent
        visible: root.liveUrl !== "" && player.playbackState === MediaPlayer.PlayingState
    }
    // Keep the TV awake while a video or slideshow runs.
    Timer {
        interval: 60000
        repeat: true
        running: root.visible && (root.slideshow || player.playbackState === MediaPlayer.PlayingState)
        onTriggered: Idle.activity()
    }
    Timer {
        id: slideTimer
        interval: 8000
        running: root.visible && root.slideshow
        repeat: true
        onTriggered: { if (root.index < root.count - 1) root.go(1); else root.slideshow = false }
    }

    // A video: its first picture with a play button (A plays it full screen).
    Rectangle {
        visible: root.isVideo
        anchors.centerIn: parent
        width: Theme.px(140)
        height: width
        radius: width / 2
        color: Qt.rgba(0.106, 0.094, 0.094, 0.6)
        Icon { anchors.centerIn: parent; name: "play"; size: Theme.px(84); tint: Theme.heading }
        MouseArea { anchors.fill: parent; onClicked: root.playVideo() }
    }

    // Top: back, where it is, Live.
    Row {
        visible: root.chrome && !root.slideshow
        x: Theme.safeX
        y: Theme.safeY
        spacing: Theme.px(16)
        RoundButton {
            onPicture: true
            label: "Back"
            onActivated: root.close()
        }
        Rectangle {
            visible: (root.entry.sectionTitle || root.where) !== ""
            height: Theme.px(60)
            width: whereLabel.implicitWidth + Theme.px(52)
            radius: height / 2
            color: Theme.onPicture
            Label {
                id: whereLabel
                anchors.centerIn: parent
                font.pixelSize: Theme.px(26)
                color: Theme.heading
                text: root.entry.sectionTitle || root.where
            }
        }
        Rectangle {
            visible: root.isLive
            height: Theme.px(60)
            width: liveRow.width + Theme.px(48)
            radius: height / 2
            color: Theme.onPicture
            Row {
                id: liveRow
                anchors.centerIn: parent
                spacing: Theme.px(10)
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "live"; size: Theme.px(28); tint: Theme.heading }
                Label { anchors.verticalCenter: parent.verticalCenter; font.pixelSize: Theme.px(26); font.weight: Font.DemiBold; color: Theme.heading; text: "Live" }
            }
        }
    }

    // Bottom: date, button prompts, filmstrip or the video's time.
    Rectangle {
        visible: root.chrome && !root.slideshow && !root.info
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.sheetInset
        height: barColumn.height + Theme.px(56)
        radius: Theme.radiusSheet
        color: Qt.rgba(0.106, 0.094, 0.094, 0.85)
        Column {
            id: barColumn
            x: Theme.px(36)
            y: Theme.px(28)
            width: parent.width - Theme.px(72)
            spacing: Theme.px(22)
            Item {
                width: parent.width
                height: Theme.px(40)
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: Theme.px(28)
                    font.weight: Font.DemiBold
                    color: Theme.heading
                    text: {
                        if (root.details.taken)
                            return Qt.formatDateTime(new Date(root.details.taken), "d MMMM yyyy · HH:mm")
                        const t = root.entry.date || 0 // from the folder: only as exact as its name
                        const lv = root.entry.level || 3
                        return !t ? "" : Qt.formatDate(new Date(t), lv >= 3 ? "d MMMM yyyy" : lv === 2 ? "MMMM yyyy" : "yyyy")
                    }
                }
                HintBar {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    hints: root.isVideo
                        ? [{ a: "select", t: "Play" }, { a: "alt", k: "I", t: "Info" }, { a: "delete", k: "S", t: "Slideshow" }]
                        : root.isLive
                        ? [{ a: "select", t: "Play again" }, { a: "alt", k: "I", t: "Info" }, { a: "delete", k: "S", t: "Slideshow" }]
                        : [{ a: "alt", k: "I", t: "Info" }, { a: "delete", k: "S", t: "Slideshow" }, { a: "select", t: "Hide" }]
                }
            }
            // Video: elapsed, bar, length.
            Row {
                visible: false
                width: parent.width
                spacing: Theme.px(24)
                function fmt(ms) { const s = Math.floor(ms / 1000); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }
                Label { id: posLabel; role: "value"; font.pixelSize: Theme.px(22); text: parent.fmt(player.position) }
                Item {
                    width: parent.width - posLabel.width - durLabel.width - 2 * parent.spacing
                    height: Theme.px(22)
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Theme.px(6); radius: height / 2; color: Theme.lineColor }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width * (player.duration > 0 ? player.position / player.duration : 0)
                        height: Theme.px(6); radius: height / 2; color: Theme.heading
                    }
                }
                Label { id: durLabel; role: "value"; font.pixelSize: Theme.px(22); text: parent.fmt(player.duration) }
            }
            // Pictures and videos around this one.
            ListView {
                id: strip
                width: parent.width
                height: Theme.px(100)
                orientation: ListView.Horizontal
                spacing: Theme.px(14)
                interactive: false
                model: root.visible ? root.count : 0
                currentIndex: root.index
                highlightRangeMode: ListView.ApplyRange
                preferredHighlightBegin: width / 2 - Theme.px(75)
                preferredHighlightEnd: width / 2 + Theme.px(75)
                highlightMoveDuration: Theme.focusMs
                delegate: Item {
                    id: thumbCell
                    required property int index
                    width: Theme.px(150)
                    height: Theme.px(100)
                    opacity: index === root.index ? 1 : 0.55
                    Image {
                        anchors.fill: parent
                        source: Files.thumb(root.itemAt(thumbCell.index).path)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -Theme.px(4)
                        color: "transparent"
                        radius: Theme.px(14)
                        border.width: Theme.px(3)
                        border.color: Theme.heading
                        visible: thumbCell.index === root.index
                    }
                    MouseArea { anchors.fill: parent; onClicked: { root.index = thumbCell.index; root.load() } }
                }
            }
        }
    }

    Sheet {
        id: infoSheet
        visible: root.info
        title: root.details.taken || root.entry.date ? Qt.formatDate(new Date(root.details.taken || root.entry.date), "d MMMM yyyy")
                                                     : (root.entry.path || "").split("/").pop()
        sheetWidth: Theme.px(720)
        onBackRequested: { root.info = false; root.forceActiveFocus() }
        Column {
            width: parent.width
            spacing: Theme.px(22)
            Repeater {
                model: [
                    ["Time", root.details.taken ? Qt.formatTime(new Date(root.details.taken), "HH:mm") : ""],
                    ["Camera", root.details.camera || ""],
                    ["Kind", (root.isLive ? "Live Photo · " : root.isVideo ? "Video · " : "") + (root.details.format || "")],
                    ["Size", root.details.size || ""],
                    ["Folder", root.entry.path ? root.entry.path.substring(0, root.entry.path.lastIndexOf("/")).split("/").slice(-3).join(" / ") : ""]
                ].filter(r => r[1] !== "")
                Row {
                    required property var modelData
                    spacing: Theme.px(24)
                    Label { width: Theme.px(160); role: "body"; color: Theme.muted; text: parent.modelData[0] }
                    Label { width: infoSheet.body.width - Theme.px(184); role: "body"; color: Theme.heading; wrapMode: Text.WordWrap; text: parent.modelData[1] }
                }
            }
            Item { width: 1; height: Theme.px(10) }
            OverlayButton {
                id: showFolder
                width: parent.width
                text: "Show in folder"
                iconName: "folder"
                focus: true
                KeyNavigation.down: fromHere
                onActivated: { const p = root.entry.path; root.close(); root.showInFolder(p) }
            }
            OverlayButton {
                id: fromHere
                width: parent.width
                text: "Slideshow from here"
                iconName: "slideshow"
                KeyNavigation.up: showFolder
                onActivated: { root.info = false; root.slideshow = true; root.chrome = false; root.forceActiveFocus() }
            }
        }
        onVisibleChanged: if (visible) showFolder.forceActiveFocus()
    }

    Keys.onPressed: (event) => {
        const k = event.key
        if (root.info)
            return
        event.accepted = true
        if (root.slideshow && !Theme.isBack(k) && k !== Qt.Key_Left && k !== Qt.Key_Right) {
            root.slideshow = false // any button stops the slideshow
            root.chrome = true
            return
        }
        if (Theme.isBack(k)) {
            if (root.slideshow) { root.slideshow = false; root.chrome = true }
            else root.close()
        } else if (k === Qt.Key_Left || k === Qt.Key_Right) {
            root.go(k === Qt.Key_Left ? -1 : 1)
        } else if (Theme.isSelect(k)) {
            if (root.isVideo)
                root.playVideo()
            else if (root.isLive && (root.liveUrl !== "" || root.entry.video))
                root.playLive(root.liveUrl !== "" ? root.liveUrl : Files.fileUrl(root.entry.video))
            else if (root.isLive && root.entry.motion)
                Files.prepareMotion(root.entry.path)
            else
                root.chrome = !root.chrome
        } else if (Theme.isAlt(k) || k === Qt.Key_I) {
            root.info = true
        } else if (Theme.isDelete(k) || k === Qt.Key_S) {
            root.slideshow = true
            root.chrome = false
        } else if (k === Qt.Key_Up || k === Qt.Key_Down) {
            root.chrome = true
        } else {
            event.accepted = false
        }
    }
}
