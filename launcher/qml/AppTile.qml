import QtQuick

// Home tile (400×225): rounded card with the app icon, the label below it.
// Focused: accent fill, lifts (focus.scale, from `scaleOrigin`) and rings.
// Search uses it smaller (cardWidth / cardHeight); `marked` outlines the
// result that Open starts.
Item {
    id: root
    property var app
    property int index
    property real cardWidth: Theme.px(Theme.layout.tile.width)
    property real cardHeight: Theme.px(Theme.layout.tile.height)
    property int labelSize: Theme.px(28)
    property real labelGap: Theme.px(22)
    property int scaleOrigin: Item.BottomLeft
    property bool marked: false
    property bool showLabel: true
    signal activated()
    signal library()

    readonly property bool blocked: Life.cleanupIncomplete
    width: cardWidth
    height: showLabel ? card.height + labelGap + label.height : card.height
    z: activeFocus ? 2 : 0

    Item {
        id: card
        width: parent.width
        height: root.cardHeight
        transformOrigin: root.scaleOrigin
        scale: root.activeFocus ? Theme.focusScale : 1
        Behavior on scale { NumberAnimation { duration: Theme.focusMs; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusCard
            color: root.activeFocus ? Theme.accent : Theme.card
        }
        FocusFrame { shown: root.activeFocus }
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusCard
            color: "transparent"
            border.color: Theme.accent
            border.width: Theme.line(3)
            visible: root.marked && !root.activeFocus
        }
        Icon {
            anchors.centerIn: parent
            isApp: true
            appPath: root.app.icon
            size: Math.round(Theme.px(Theme.layout.iconSize) * Math.min(1, root.cardHeight / Theme.px(Theme.layout.tile.height)))
            // Wordmark logos fill a wider box than square icons.
            boxWidth: Math.min(card.width - Theme.px(64), Math.round(size * 1.9))
            tint: root.activeFocus ? Theme.onFocus : root.blocked ? Theme.faint : Theme.accent
        }
    }
    Label {
        id: label
        visible: root.showLabel
        anchors.top: card.bottom
        anchors.topMargin: root.labelGap
        x: Theme.px(4)
        width: parent.width - x
        elide: Text.ElideRight
        font.pixelSize: root.labelSize
        font.weight: Font.DemiBold
        text: root.app.label
        color: root.blocked ? Theme.muted : Theme.heading
    }

    Keys.onPressed: (event) => {
        if (Theme.isSelect(event.key)) {
            event.accepted = true
            root.activated()
        } else if (Theme.isAlt(event.key) && (root.app.type === "moonlight" || root.app.type === "library")) {
            event.accepted = true
            root.library()
        }
    }
    MouseArea {
        anchors.fill: card
        onClicked: { root.forceActiveFocus(); root.activated() }
    }
}
