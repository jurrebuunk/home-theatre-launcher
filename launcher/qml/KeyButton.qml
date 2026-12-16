import QtQuick

// One on-screen keyboard key. Focus is drawn from `highlighted` (the
// keyboard keeps a cursor instead of moving Qt focus between 50 keys).
Rectangle {
    id: root
    property string text
    property string iconName
    property bool highlighted: false
    property bool primary: false
    signal clicked()
    signal hovered()

    readonly property color fg: highlighted || primary ? Theme.onFocus : Theme.heading

    radius: primary ? height / 2 : Theme.radiusKey
    color: highlighted ? Theme.focusFill : primary ? Theme.accent : Theme.raised

    FocusFrame { shown: root.highlighted; cornerRadius: root.radius }
    Label {
        anchors.centerIn: parent
        visible: root.iconName === ""
        role: root.primary ? "item" : "value"
        font.pixelSize: root.primary ? Theme.px(26) : Theme.px(30)
        font.weight: Font.Medium
        text: root.text
        color: root.fg
    }
    Icon {
        anchors.centerIn: parent
        visible: root.iconName !== ""
        name: root.iconName
        size: Theme.px(36)
        tint: root.fg
    }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onPositionChanged: if (!root.highlighted && Theme.pointerMoved()) root.hovered()
        onClicked: root.clicked()
    }
}
