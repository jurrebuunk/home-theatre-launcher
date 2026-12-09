import QtQuick

// Focus ring drawn outside the element (ring 4, offset 6) so focus never
// moves layout. `cornerRadius` is the element's own corner radius; the ring
// follows it at its distance.
Rectangle {
    property bool shown: parent.activeFocus
    property real cornerRadius: Theme.radiusCard
    anchors.fill: parent
    anchors.margins: -(Theme.focusOffset + Theme.focusWidth)
    radius: cornerRadius > 0 ? cornerRadius + Theme.focusOffset + Theme.focusWidth : 0
    color: "transparent"
    border.color: Theme.focusRing
    border.width: Theme.focusWidth
    visible: shown
    z: 10
}
