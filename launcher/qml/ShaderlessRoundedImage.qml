import QtQuick
import QtQuick.Effects

// Draws `image` with rounded corners (MultiEffect mask; the software
// renderer gets square corners).
Item {
    id: root
    property Item image
    property real radius: Theme.radiusCard
    readonly property bool canMask: GraphicsInfo.api !== GraphicsInfo.Software

    Rectangle {
        id: shape
        anchors.fill: parent
        radius: root.radius
        visible: false
        layer.enabled: true
    }
    MultiEffect {
        anchors.fill: parent
        visible: root.canMask
        source: root.image
        maskEnabled: true
        maskSource: shape
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
    }
    ShaderEffectSource {
        anchors.fill: parent
        visible: !root.canMask
        sourceItem: root.image
    }
}
