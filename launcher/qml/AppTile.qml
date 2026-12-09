import QtQuick

// Home tile (400×225): rounded card with the app icon, the label below it.
// Focused: accent fill, lifts (focus.scale, from the bottom-left corner) and
// rings; the others rest at focus.dimRest opacity.
Item {
    id: root
    property var app
    property int index
    property bool rowFocused: true   // some tile of the row has focus
    signal activated()
    signal library()

    readonly property bool blocked: Life.cleanupIncomplete
    width: Theme.px(Theme.layout.tile.width)
    height: card.height + Theme.px(22) + label.height
    z: activeFocus ? 2 : 0
    opacity: activeFocus || !rowFocused ? 1 : Theme.dimRest
    Behavior on opacity { NumberAnimation { duration: Theme.focusMs } }

    Item {
        id: card
        width: parent.width
        height: Theme.px(Theme.layout.tile.height)
        transformOrigin: Item.BottomLeft
        scale: root.activeFocus ? Theme.focusScale : 1
        Behavior on scale { NumberAnimation { duration: Theme.focusMs; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusCard
            color: root.activeFocus ? Theme.accent : Theme.card
        }
        FocusFrame { shown: root.activeFocus }
        Icon {
            anchors.centerIn: parent
            isApp: true
            appPath: root.app.icon
            size: Theme.px(Theme.layout.iconSize)
            // Wordmark logos fill a wider box than square icons.
            boxWidth: Math.min(card.width - Theme.px(64), Math.round(size * 1.9))
            tint: root.activeFocus ? Theme.onFocus : root.blocked ? Theme.faint : Theme.accent
        }
    }
    Label {
        id: label
        anchors.top: card.bottom
        anchors.topMargin: Theme.px(22)
        x: Theme.px(4)
        width: parent.width - x
        font.pixelSize: Theme.px(28)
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
