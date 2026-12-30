import QtQuick

// AirPlay music in front: the launcher stays up and shows what the iPhone
// plays (cover art, title, artist, album) over the cover, with play/pause and
// skip that go back to the phone. Menu opens the in-app menu (Suspend, Close).
FocusScope {
    id: root
    property bool shown: false
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.focusMs } }
    onShownChanged: if (shown) Qt.callLater(() => playButton.forceActiveFocus())

    readonly property var player: (Mpris.revision, Mpris.playerFor("airplay"))
    readonly property bool playing: player.playing !== false
    readonly property string art: player.art || ""
    // Like the sleep screen: fanart.tv art for the artist (or the title),
    // else the cover blurred.
    readonly property string fanart: {
        if (!root.visible || root.waiting)
            return ""
        MediaArt.revision
        if (player.artist)
            return MediaArt.backdrop("artist-name", String(player.artist).split(",")[0])
        return player.title ? MediaArt.backdrop("title", player.title) : ""
    }
    // Mirroring or video whose picture is not up yet: no controls, just wait.
    readonly property bool waiting: AirPlay.mode !== "audio"

    MouseArea { anchors.fill: parent }
    Rectangle { anchors.fill: parent; color: Theme.bg }
    FadePicture {
        anchors.fill: parent
        source: root.fanart !== "" ? root.fanart : root.art
        blurred: root.fanart === ""
    }
    Rectangle {
        anchors.fill: parent
        color: Theme.scrim
        opacity: root.fanart !== "" ? 0.6 : 0.82
        Behavior on opacity { NumberAnimation { duration: 800 } }
    }

    Label {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Theme.safeY
        anchors.rightMargin: Theme.safeX
        role: "clock"
        text: Clock.text
    }

    Column {
        visible: root.waiting
        anchors.left: parent.left
        anchors.leftMargin: Theme.safeX
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.px(140)
        spacing: Theme.px(26)
        Label {
            role: "hero"
            text: AirPlay.device || "iPhone"
        }
        Row {
            topPadding: Theme.px(10)
            spacing: Theme.px(28)
            IndeterminateBar {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(480)
                running: root.visible && root.waiting
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                font.pixelSize: Theme.px(30)
                text: AirPlay.mode === "video" ? "Loading video…" : "Waiting for the picture…"
            }
        }
    }

    Row {
        visible: !root.waiting
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.safeX
        anchors.rightMargin: Theme.safeX
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(80)
        Rectangle {
            id: cover
            width: Theme.px(600)
            height: width
            radius: Theme.radiusCard
            color: Theme.card
            clip: true
            Image {
                anchors.fill: parent
                source: root.art
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(width, height)
                asynchronous: true
                visible: status === Image.Ready
            }
            Icon {
                anchors.centerIn: parent
                visible: root.art === ""
                name: "sound"
                size: Theme.px(180)
                tint: Theme.accent
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - cover.width - parent.spacing
            spacing: Theme.px(22)
            Label {
                width: parent.width
                role: "hero"
                font.pixelSize: Theme.px(112)
                elide: Text.ElideRight
                text: root.player.title || "AirPlay"
            }
            Label {
                width: parent.width
                role: "title"
                font.pixelSize: Theme.px(48)
                elide: Text.ElideRight
                visible: text !== ""
                text: root.player.artist || ""
            }
            Label {
                width: parent.width
                role: "body"
                font.pixelSize: Theme.px(34)
                elide: Text.ElideRight
                text: (root.player.album ? root.player.album + " · " : "") + "from " + (AirPlay.device || "iPhone")
            }
            Row {
                topPadding: Theme.px(34)
                spacing: Theme.px(18)
                FlatButton {
                    id: prevButton
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "chevron-left"
                    Accessible.name: "Previous"
                    KeyNavigation.right: playButton
                    onActivated: Mpris.control("airplay", "Previous")
                }
                FlatButton {
                    id: playButton
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: root.playing ? "pause" : "play"
                    text: root.playing ? "Pause" : "Play"
                    KeyNavigation.left: prevButton
                    KeyNavigation.right: nextButton
                    onActivated: Mpris.control("airplay", "PlayPause")
                }
                FlatButton {
                    id: nextButton
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "chevron-right"
                    Accessible.name: "Next"
                    KeyNavigation.left: playButton
                    onActivated: Mpris.control("airplay", "Next")
                }
            }
        }
    }

    HintBar {
        visible: !root.waiting
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: Theme.safeX
        anchors.bottomMargin: Theme.safeY
        hints: [{ a: "select", t: "Select" }, { a: "menu", t: "Menu" }, { a: "back", t: "Suspend" }]
    }
    Keys.onPressed: (event) => {
        if (Theme.isBack(event.key)) {
            event.accepted = true
            Life.suspend()
        } else if (event.key === Qt.Key_Menu) {
            event.accepted = true // the menu button already opens the in-app menu (OverlayState)
        } else if (event.key === Qt.Key_MediaTogglePlayPause || event.key === Qt.Key_MediaPlay
                   || event.key === Qt.Key_MediaPause) {
            event.accepted = true
            Mpris.control("airplay", "PlayPause")
        } else if (event.key === Qt.Key_MediaNext) {
            event.accepted = true
            Mpris.control("airplay", "Next")
        } else if (event.key === Qt.Key_MediaPrevious) {
            event.accepted = true
            Mpris.control("airplay", "Previous")
        }
    }
}
