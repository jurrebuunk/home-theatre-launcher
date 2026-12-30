import QtQuick
import QtQuick.Shapes

// "Still running" over a card (a suspended app on home, the running game in
// a library): the card darkens, a soft light rises from its bottom-left
// corner behind a pause mark and a short text.
Item {
    id: root
    property string text
    property real textSize: Theme.px(32)
    property real margin: Theme.px(28)
    anchors.fill: parent

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusCard
        color: Qt.rgba(0.106, 0.094, 0.094, 0.62)
    }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: 0; centerY: root.height
                focalX: 0; focalY: root.height
                centerRadius: Math.max(root.width, root.height) * 1.3
                GradientStop { position: 0.0; color: Qt.rgba(0.925, 0.914, 0.914, 0.2) }
                GradientStop { position: 0.38; color: Qt.rgba(0.925, 0.914, 0.914, 0.07) }
                GradientStop { position: 0.65; color: Qt.rgba(0.925, 0.914, 0.914, 0) }
            }
            PathRectangle {
                x: 0; y: 0
                width: root.width; height: root.height
                radius: Theme.radiusCard
            }
        }
    }
    Row {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: root.margin
        anchors.rightMargin: root.margin
        anchors.bottomMargin: root.margin * 0.86
        spacing: Math.round(root.textSize * 0.44)
        Icon {
            id: mark
            anchors.verticalCenter: parent.verticalCenter
            name: "pause"
            size: Math.round(root.textSize * 1.25)
            tint: Theme.heading
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - mark.width - parent.spacing
            elide: Text.ElideRight
            font.pixelSize: Math.round(root.textSize)
            font.weight: Font.DemiBold
            color: Theme.heading
            text: root.text
        }
    }
}
