import QtQuick

Item {
    id: root
    property bool checked: false
    property string text
    property string iconName
    signal toggled()

    activeFocusOnTab: true
    implicitWidth: row.implicitWidth + Theme.px(48)
    implicitHeight: Theme.px(56)
    width: implicitWidth
    height: implicitHeight

    readonly property color fg: activeFocus ? Theme.onFocus : Theme.heading

    Rectangle { anchors.fill: parent; radius: height / 2; color: root.activeFocus ? Theme.focusFill : Theme.raised }
    FocusFrame { cornerRadius: root.height / 2 }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.px(16)
        Rectangle {
            width: Theme.px(36)
            height: width
            anchors.verticalCenter: parent.verticalCenter
            radius: Theme.px(8)
            color: root.checked ? (root.activeFocus ? Theme.bg : Theme.accent) : "transparent"
            border.color: root.activeFocus ? Theme.bg : Theme.muted
            border.width: root.checked ? 0 : Theme.line(2)
            Icon {
                anchors.centerIn: parent
                visible: root.checked
                name: "check"
                size: Theme.px(28)
                tint: root.activeFocus ? Theme.heading : Theme.bg
            }
        }
        Icon {
            visible: root.iconName !== ""
            name: root.iconName
            size: Theme.px(28)
            tint: root.activeFocus ? Theme.onFocus : Theme.accent
            anchors.verticalCenter: parent.verticalCenter
        }
        Label {
            text: root.text
            color: root.fg
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    Keys.onPressed: (event) => {
        if (Theme.isSelect(event.key)) {
            event.accepted = true
            root.checked = !root.checked
            root.toggled()
        }
    }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onPositionChanged: Theme.hoverFocus(root)
        onClicked: { root.forceActiveFocus(); root.checked = !root.checked; root.toggled() }
    }
}
