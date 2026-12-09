import QtQuick

// Four player lights, the player's own lit (as on a Wii Remote).
Row {
    property int player: 0
    property color lit: Theme.accent
    property color dim: Theme.lineColor
    spacing: Theme.px(5)
    Repeater {
        model: 4
        Rectangle {
            width: Theme.px(14)
            height: Theme.px(8)
            radius: Theme.px(2)
            color: index + 1 === parent.player ? parent.lit : parent.dim
        }
    }
}
