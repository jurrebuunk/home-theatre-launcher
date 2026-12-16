import QtQuick

// Rounded list card (menus, sheets): icon, title, optional mono subtitle and
// a value or trailing items on the right. Focused: heading fill, dark text,
// focus ring.
Item {
    id: root
    property string text
    property string subtitle
    property string iconName
    property color iconTint: Theme.accent
    property string value
    property string valueIcon
    property color valueColor: Theme.muted
    property bool danger: false
    property bool dashed: false       // an empty slot
    property real rowHeight: Theme.px(96)
    default property alias trailing: trailingRow.data
    signal activated()

    activeFocusOnTab: true
    width: parent ? parent.width : 0
    height: rowHeight
    readonly property bool lit: activeFocus
    readonly property color fg: lit ? Theme.onFocus : danger ? Theme.danger : dashed ? Theme.muted : Theme.heading
    readonly property color sub: lit ? Theme.onFocus : Theme.muted

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusCard
        color: root.lit ? Theme.focusFill : root.dashed ? "transparent" : Theme.raised
        border.color: root.dashed && !root.lit ? Theme.lineColor : "transparent"
        border.width: root.dashed && !root.lit ? Theme.line(2) : 0
    }
    FocusFrame {}
    Icon {
        id: icon
        visible: root.iconName !== ""
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(26)
        anchors.verticalCenter: parent.verticalCenter
        name: root.iconName
        size: Theme.px(36)
        tint: root.lit ? Theme.onFocus : root.danger ? Theme.danger : root.dashed ? Theme.faint : root.iconTint
    }
    Column {
        anchors.left: icon.visible ? icon.right : parent.left
        anchors.leftMargin: Theme.px(icon.visible ? 22 : 26)
        anchors.right: trailingRow.left
        anchors.rightMargin: Theme.px(20)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(6)
        Label {
            width: parent.width
            text: root.text
            color: root.fg
            font.weight: root.lit ? Font.DemiBold : root.dashed ? Font.Normal : Font.Medium
        }
        Label {
            visible: root.subtitle !== ""
            width: parent.width
            role: "value"
            font.pixelSize: Theme.px(19)
            font.letterSpacing: Theme.px(19) * 0.06
            font.capitalization: Font.AllUppercase
            text: root.subtitle
            color: root.sub
        }
    }
    Row {
        id: trailingRow
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(26)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(16)
        Icon {
            visible: root.valueIcon !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: root.valueIcon
            size: Theme.px(30)
            tint: root.lit ? Theme.onFocus : Theme.muted
        }
        Label {
            visible: root.value !== ""
            anchors.verticalCenter: parent.verticalCenter
            role: "value"
            font.pixelSize: Theme.px(22)
            text: root.value
            color: root.lit ? Theme.onFocus : root.valueColor
        }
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
