import QtQuick

// Pill switch. `inverted`: drawn on a focused (light) row.
Rectangle {
    id: root
    property bool checked: false
    property bool inverted: false
    property color knob: inverted ? Theme.heading : Theme.heading
    width: Theme.px(72)
    height: Theme.px(40)
    radius: height / 2
    color: checked ? (inverted ? Theme.bg : Theme.accent) : (inverted ? Qt.rgba(0, 0, 0, 0.18) : Theme.lineColor)

    Rectangle {
        width: parent.height - Theme.px(10)
        height: width
        radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        x: root.checked ? parent.width - width - Theme.px(5) : Theme.px(5)
        color: root.checked ? (root.inverted ? Theme.heading : Theme.bg) : (root.inverted ? Theme.bg : Theme.muted)
        Behavior on x { NumberAnimation { duration: Theme.focusMs; easing.type: Easing.OutCubic } }
    }
}
