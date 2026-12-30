import QtQuick
import QtQuick.Effects

// Idle / sleep screen: large clock and date; nothing to select. Bottom right
// the apps still running: the one playing media (MPRIS: Spotify, a browser,
// …) biggest, with title, artist, art and progress, the others smaller above
// it. Behind it all, first one found: fanart.tv art for what plays, its art
// blurred, the big app's own picture (a game's background or box art, an
// app's backdrop), the configured background. Input is handled (and
// swallowed) by IdleMonitor in C++.
Item {
    id: root
    readonly property var bg: Idle.background
    readonly property var np: Mpris.nowPlaying
    readonly property bool media: np.playing === true && Cfg.idle.nowPlaying.enable !== false

    function appFor(id) { return Cfg.apps.find(a => a.id === id) || null }
    // A running app as shown here: {id, title, sub, art, portrait, picture, blurPicture}.
    function itemFor(entry) {
        const a = appFor(entry.id) || {}
        const lib = a.type === "moonlight" || a.type === "library"
        const s = entry.session || {}
        const m = (Mpris.revision, Mpris.forApp(entry.id))
        let picture = "", blurPicture = false
        if (lib && entry.title !== "") {
            Info.revision
            const info = a.type === "moonlight" ? Info.info("stream", entry.title) : Info.info("wii", entry.title, s.file || "")
            picture = info.hero || ""
            if (picture === "" && entry.art) { picture = entry.art; blurPicture = true }
        } else {
            const f = a.backdropFanart || {}
            if ((a.backdropOn || []).indexOf("sleep") >= 0) {
                MediaArt.revision
                picture = f.kind ? MediaArt.backdrop(f.kind, f.id) : ""
                if (picture === "" && a.backdrop)
                    picture = Theme.picture(a.backdrop)
            }
        }
        return {
            id: entry.id,
            title: entry.title !== "" ? entry.title : m.title ? m.title : (a.label || entry.label),
            sub: entry.title !== "" || m.title ? (a.label || "") : "",
            art: entry.art || "",
            icon: a.icon || "",
            portrait: lib && !!entry.art,
            picture: picture,
            blurPicture: blurPicture
        }
    }
    readonly property var running: {
        const out = []
        // Asleep over the app in front: it comes first.
        if (Life.state === "running" && Life.appId !== "")
            out.push(itemFor({ id: Life.appId, title: Life.session.appName || "", art: Life.session.art || "",
                               session: Life.session, label: Life.appLabel }))
        for (const e of Life.suspended)
            out.push(itemFor(e))
        return out
    }
    // Darker than home: behavior.idle.scrim, else a step past home's backdrop scrim.
    readonly property real scrim: Cfg.idle.scrim !== undefined && Cfg.idle.scrim !== null ? Cfg.idle.scrim
                                : Math.min(0.92, (Theme.layout.backdrop.scrim || 0.7) + 0.12)
    // The big one: what plays, else the newest suspended app.
    readonly property var big: media ? null : (running.length > 0 ? running[0] : null)
    readonly property var smaller: running.filter(r => media ? r.id !== np.appId : r !== big)

    // fanart.tv for the artist (music) or the title (a film or show).
    readonly property string fanartUrl: {
        if (!media || Cfg.idle.nowPlaying.fanart === false || !Idle.idle)
            return ""
        MediaArt.revision
        if (np.artist)
            return MediaArt.backdrop("artist-name", String(np.artist).split(",")[0])
        return MediaArt.backdrop("title", np.title || "")
    }
    readonly property string pictureUrl: fanartUrl !== "" ? fanartUrl
                                       : media && np.art ? np.art
                                       : big ? big.picture : ""
    readonly property bool blurred: fanartUrl === "" && (media ? !!np.art : (big ? big.blurPicture : false))

    visible: opacity > 0
    opacity: Idle.idle ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 600 } }

    BackgroundView {
        anchors.fill: parent
        bg: root.bg
        images: Idle.images
        dim: Math.max(root.bg.dim || 0, root.scrim)
        blur: root.bg.blur || 0
        visible: !own.hasPicture || ownLayer.opacity < 1
    }

    // The picture of what plays (or of the running app), over the background.
    Item {
        id: ownLayer
        anchors.fill: parent
        opacity: own.hasPicture && root.pictureUrl !== "" ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 800 } }
        // Cover blurred first, the scraped picture fades over it when it comes.
        FadePicture {
            id: own
            anchors.fill: parent
            source: root.pictureUrl
            blurred: root.blurred
        }
        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: root.scrim
        }
    }

    StatusIcons {
        visible: Cfg.idle.showStatus
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Theme.safeY
        anchors.rightMargin: Theme.safeX
        opacity: 0.85
    }

    Column {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: Theme.safeX
        anchors.bottomMargin: Theme.px(80)
        spacing: Theme.px(10)
        Label {
            role: "idleClock"
            lineHeight: 0.9
            text: Clock.text
        }
        Label {
            role: "idleDate"
            font.weight: Font.DemiBold
            font.letterSpacing: -0.02 * roleSize
            text: Clock.dateText
            leftPadding: Theme.px(14)
        }
    }

    // Running apps: no cards, no buttons — part of the picture.
    Column {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: Theme.safeX
        anchors.bottomMargin: Theme.px(88)
        spacing: Theme.px(36)

        // The others, smaller, above.
        Column {
            anchors.right: parent.right
            spacing: Theme.px(16)
            visible: root.smaller.length > 0
            Repeater {
                model: root.smaller
                Row {
                    required property var modelData
                    anchors.right: parent.right
                    spacing: Theme.px(18)
                    layoutDirection: Qt.RightToLeft
                    Thumb {
                        anchors.verticalCenter: parent.verticalCenter
                        item: parent.modelData
                        h: Theme.px(72)
                        w: Theme.px(72)
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, Theme.px(520))
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                        font.pixelSize: Theme.px(28)
                        font.weight: Font.DemiBold
                        text: parent.modelData.title
                    }
                }
            }
        }

        // The big one: what plays, or the newest running app.
        Row {
            anchors.right: parent.right
            visible: root.media || root.big !== null
            spacing: Theme.px(40)
            layoutDirection: Qt.RightToLeft

            Item {
                width: root.media ? (art.status === Image.Ready ? Theme.px(240) : 0) : bigThumb.width
                height: Theme.px(240)
                visible: width > 0
                anchors.bottom: parent.bottom
                Image {
                    id: art
                    anchors.fill: parent
                    source: root.media ? (root.np.art || "") : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(480, 480)
                    asynchronous: true
                    visible: false
                }
                ShaderlessRoundedImage {
                    anchors.fill: parent
                    image: art
                    radius: Theme.px(24)
                    visible: root.media && art.status === Image.Ready
                }
                Thumb {
                    id: bigThumb
                    visible: !root.media && root.big !== null
                    item: root.big || ({})
                    h: Theme.px(240)
                    w: root.big && root.big.portrait ? Theme.px(180) : Theme.px(240)
                }
            }
            Column {
                anchors.bottom: parent.bottom
                spacing: Theme.px(12)
                width: Math.min(Theme.px(640), Math.max(titleLabel.implicitWidth, subLabel.implicitWidth,
                                                       progressBox.visible ? Theme.px(320) : 0))
                Label {
                    id: titleLabel
                    width: parent.width
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideRight
                    maximumLineCount: 2
                    wrapMode: Text.WordWrap
                    font.pixelSize: Theme.px(56)
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.02 * Theme.px(56)
                    lineHeight: 1.05
                    text: root.media ? (root.np.title || "") : root.big ? root.big.title : ""
                }
                Label {
                    id: subLabel
                    width: parent.width
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideRight
                    visible: text !== ""
                    font.pixelSize: Theme.px(34)
                    font.weight: Font.Medium
                    color: Theme.text
                    text: root.media ? (root.np.artist || "") : root.big ? root.big.sub : ""
                }
                Item {
                    id: progressBox
                    width: parent.width
                    height: Theme.px(18)
                    visible: root.media && (root.np.lengthMs || 0) > 0
                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        width: Theme.px(320)
                        height: Theme.px(4)
                        radius: height / 2
                        color: Qt.rgba(0.925, 0.914, 0.914, 0.25)
                        Rectangle {
                            height: parent.height
                            radius: height / 2
                            color: Theme.heading
                            width: parent.width * Math.max(0, Math.min(1, ticker.position / Math.max(1, root.np.lengthMs || 1)))
                        }
                    }
                }
            }
        }
    }
    // The position moves on between MPRIS reads.
    Timer {
        id: ticker
        property real position: 0
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.visible && root.media
        onTriggered: position = (root.np.positionMs || 0) + Math.max(0, Date.now() - (root.np.positionAt || Date.now()))
    }

    // A running app's picture: its box art, else its icon on a tile.
    component Thumb: Item {
        id: thumb
        property var item: ({})
        property real w
        property real h
        width: w
        height: h
        Image {
            id: thumbArt
            anchors.fill: parent
            source: thumb.item.art || ""
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(thumb.w * 2, thumb.h * 2)
            asynchronous: true
            visible: false
        }
        ShaderlessRoundedImage {
            anchors.fill: parent
            image: thumbArt
            radius: Math.round(thumb.h / 10)
            visible: thumbArt.status === Image.Ready
        }
        Rectangle {
            anchors.fill: parent
            radius: Math.round(thumb.h / 10)
            color: Theme.raised
            visible: thumbArt.status !== Image.Ready
            Icon {
                anchors.centerIn: parent
                isApp: true
                appPath: thumb.item.icon || ""
                size: Math.round(thumb.h * 0.55)
                boxWidth: Math.round(thumb.w * 0.8)
                tint: Theme.accent
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: Idle.idle
    }
}
