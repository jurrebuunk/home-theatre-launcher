import QtQuick

// Battery as four bars in a rounded outline; low levels add the percentage
// in the warning colour.
Row {
    id: root
    property int percent: -1
    property color tint: Theme.heading
    property int size: Theme.px(30)
    property bool showPercent: percent >= 0 && percent <= 20
    readonly property bool low: percent >= 0 && percent <= 20
    readonly property color tone: low && tint === Theme.heading ? Theme.warning : tint
    spacing: Theme.px(12)
    visible: percent >= 0
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: bars.width + Theme.px(10)
        height: Theme.px(24)
        radius: Theme.px(6)
        color: "transparent"
        border.color: root.low ? root.tone : Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.65)
        border.width: Theme.line(2)
        Row {
            id: bars
            anchors.centerIn: parent
            spacing: Theme.px(3)
            Repeater {
                model: 4
                Rectangle {
                    width: Theme.px(7)
                    height: Theme.px(14)
                    radius: Theme.px(2)
                    color: root.percent > index * 25 ? root.tone : "transparent"
                }
            }
        }
    }
    Label {
        visible: root.showPercent
        anchors.verticalCenter: parent.verticalCenter
        role: "value"
        font.pixelSize: Theme.px(22)
        text: root.percent + "%"
        color: root.tone
    }
}
