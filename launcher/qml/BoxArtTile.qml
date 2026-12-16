import QtQuick

// Box art card (200×267, radius 20). Focused: lifts from the bottom-left,
// rings and shows its name below; the others rest dimmed. A "Running" badge
// marks what runs on the host right now.
Item {
    id: root
    property string name
    property string art
    property bool running
    property bool focused: activeFocus
    property bool rowFocused: true
    signal activated()
    signal hovered()

    width: Theme.px(Theme.layout.boxArt.width)
    height: card.height + Theme.px(18) + nameLabel.height
    z: focused ? 2 : 0
    opacity: focused || !rowFocused ? 1 : Theme.dimRest
    Behavior on opacity { NumberAnimation { duration: Theme.focusMs } }

    Item {
        id: card
        width: parent.width
        height: Theme.px(Theme.layout.boxArt.height)
        transformOrigin: Item.BottomLeft
        scale: root.focused ? Theme.focusScale : 1
        Behavior on scale { NumberAnimation { duration: Theme.focusMs; easing.type: Easing.OutCubic } }

        Rectangle {
            id: mask
            anchors.fill: parent
            radius: Theme.radiusCard
            color: Theme.card
            clip: true
            Label {
                anchors.centerIn: parent
                visible: cover.status !== Image.Ready
                role: "display"
                font.pixelSize: Theme.px(56)
                color: Theme.faint
                text: root.name.split(" ").slice(0, 2).map(w => w.charAt(0)).join("").toUpperCase()
            }
        }
        // Rounded corners without a shader: the picture is drawn into a layer
        // clipped by the card's shape.
        Image {
            id: cover
            anchors.fill: parent
            source: root.art
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(width * 1.2, height * 1.2)
            asynchronous: true
            smooth: true
            visible: false
        }
        ShaderlessRoundedImage {
            anchors.fill: parent
            image: cover
            radius: Theme.radiusCard
            visible: cover.status === Image.Ready
        }
        FocusFrame { shown: root.focused }

        Rectangle {
            visible: root.running
            x: Theme.px(12)
            y: Theme.px(12)
            height: Theme.px(36)
            width: badge.implicitWidth + Theme.px(24)
            radius: height / 2
            color: Theme.accent
            Row {
                id: badge
                anchors.centerIn: parent
                spacing: Theme.px(4)
                Icon { name: "play"; size: Theme.px(20); tint: Theme.onFocus; anchors.verticalCenter: parent.verticalCenter }
                Label {
                    text: "Running"
                    font.pixelSize: Theme.px(18)
                    font.weight: Font.DemiBold
                    color: Theme.onFocus
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }
    Label {
        id: nameLabel
        anchors.top: card.bottom
        anchors.topMargin: Theme.px(18)
        width: Math.max(parent.width, implicitWidth)
        elide: Text.ElideNone
        font.pixelSize: Theme.px(24)
        font.weight: Font.DemiBold
        text: root.name
        visible: root.focused
    }

    MouseArea {
        anchors.fill: card
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onPositionChanged: if (!root.focused && Theme.pointerMoved()) root.hovered()
        onClicked: root.activated()
    }
}
