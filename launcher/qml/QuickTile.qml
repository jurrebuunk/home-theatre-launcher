import QtQuick

// Quick setting in the in-app menu grid: icon and value on top, label below.
Item {
    id: root
    property string text
    property string iconName
    property string value
    property bool warn: false
    signal activated()

    activeFocusOnTab: true
    height: Theme.px(136)
    readonly property bool lit: activeFocus

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusCard
        color: root.lit ? Theme.focusFill : Theme.raised
    }
    FocusFrame {}
    Icon {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.margins: Theme.px(22)
        name: root.iconName
        size: Theme.px(36)
        tint: root.lit ? Theme.onFocus : Theme.accent
    }
    Label {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.px(22)
        role: "value"
        text: root.value
        color: root.lit ? Theme.onFocus : root.warn ? Theme.warning : Theme.muted
    }
    Label {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.px(22)
        font.pixelSize: Theme.px(24)
        text: root.text
        color: root.lit ? Theme.onFocus : Theme.heading
        font.weight: root.lit ? Font.DemiBold : Font.Medium
    }
    Keys.onPressed: (event) => {
        if (Theme.isSelect(event.key)) {
            event.accepted = true
            root.activated()
        }
    }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onPositionChanged: Theme.hoverFocus(root)
        onClicked: { root.forceActiveFocus(); root.activated() }
    }
}
