import QtQuick

// Idle screen: large clock and date over a colour, image, slideshow or
// video. Input is handled (and swallowed) by IdleMonitor in C++.
Item {
    id: root
    readonly property var bg: Idle.background

    visible: opacity > 0
    opacity: Idle.idle ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 600 } }

    BackgroundView {
        anchors.fill: parent
        bg: root.bg
        images: Idle.images
        dim: root.bg.dim
        blur: root.bg.blur || 0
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

    MouseArea {
        anchors.fill: parent
        enabled: Idle.idle
    }
}
