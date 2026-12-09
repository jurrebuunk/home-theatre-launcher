import QtQuick
import QtQuick.Effects

// The picture behind everything: the focused item's artwork fills the
// screen and cross-fades (motion.backdrop) when focus moves; one flat scrim
// keeps text readable. No picture: the configured background shows.
Item {
    id: root
    property string source: ""        // image URL; "" shows `fallback`
    property real scrim: Theme.layout.backdrop.scrim
    property real blur: Theme.layout.backdrop.blur
    property bool showFallback: true
    property bool playing: true

    readonly property bool canBlur: GraphicsInfo.api !== GraphicsInfo.Software
    readonly property int blurPx: canBlur ? Math.min(64, Theme.px(blur)) : 0

    // Pictures change after a short settle, so scrolling a row is calm.
    property string shown: ""
    onSourceChanged: settle.restart()
    Timer {
        id: settle
        interval: root.shown === "" ? 0 : 180
        onTriggered: root.shown = root.source
    }

    BackgroundView {
        anchors.fill: parent
        visible: root.showFallback
        readonly property var cfg: Theme.layout.background
        bg: cfg
        images: Idle.imagesFor(cfg)
        dim: cfg.dim
        blur: cfg.blur
        playing: root.playing && root.shown === ""
    }

    Item {
        id: pics
        anchors.fill: parent
        anchors.margins: -root.blurPx
        visible: root.blurPx === 0
        property int front: 0
        property var urls: ["", ""]
        Repeater {
            model: 2
            Image {
                anchors.fill: parent
                source: pics.urls[index]
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(root.width, root.height)
                asynchronous: true
                cache: true
                opacity: index === pics.front && status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.backdropMs; easing.type: Easing.OutCubic } }
            }
        }
    }
    Connections {
        target: root
        function onShownChanged() {
            if (pics.urls[pics.front] === root.shown)
                return
            const next = 1 - pics.front
            const u = pics.urls.slice()
            u[next] = root.shown
            pics.urls = u
            pics.front = next
        }
    }
    Component.onCompleted: {
        pics.urls = [source, ""]
        shown = source
    }
    MultiEffect {
        anchors.fill: pics
        visible: root.blurPx > 0 && root.shown !== ""
        source: visible ? pics : null
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1
        blurMax: Math.max(1, root.blurPx)
    }
    Rectangle {
        anchors.fill: parent
        color: Theme.scrim
        opacity: root.scrim
        Behavior on opacity { NumberAnimation { duration: Theme.backdropMs } }
    }
}
