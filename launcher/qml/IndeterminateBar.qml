import QtQuick

// Indeterminate progress: a rounded segment running along a faint track.
Rectangle {
    id: track
    property bool running: visible
    property color segmentColor: Theme.heading
    implicitWidth: Theme.px(480)
    implicitHeight: Theme.px(6)
    radius: height / 2
    color: Qt.rgba(Theme.heading.r, Theme.heading.g, Theme.heading.b, 0.18)
    clip: true

    Rectangle {
        id: segment
        width: Math.max(track.height, track.width / 3)
        height: track.height
        radius: height / 2
        color: track.segmentColor
        x: -width
        NumberAnimation on x {
            running: track.running
            loops: Animation.Infinite
            from: -segment.width
            to: track.width
            duration: 1600
        }
    }
}
