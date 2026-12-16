import QtQuick

// Top row of a library on the picture: back, a pill naming the source (host
// or console), header actions on the right, the clock.
Item {
    id: root
    property string title
    property string titleIcon
    property bool titleChevron: false
    property alias backItem: back
    property alias titleItem: titlePill
    default property alias actions: actionRow.data
    signal backRequested()
    signal titleActivated()
    signal downPressed()

    height: Theme.px(60)
    RoundButton {
        id: back
        onPicture: true
        label: "Back to Home"
        anchors.verticalCenter: parent.verticalCenter
        KeyNavigation.right: titlePill
        Keys.onDownPressed: root.downPressed()
        onActivated: root.backRequested()
    }
    Item {
        id: titlePill
        activeFocusOnTab: true
        anchors.left: back.right
        anchors.leftMargin: Theme.px(16)
        anchors.verticalCenter: parent.verticalCenter
        height: Theme.px(60)
        width: pillRow.implicitWidth + Theme.px(48)
        KeyNavigation.left: back
        KeyNavigation.right: actionRow.children.length > 0 ? actionRow.children[0] : null
        Keys.onDownPressed: root.downPressed()
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: titlePill.activeFocus ? Theme.focusFill : Theme.onPicture
        }
        FocusFrame { cornerRadius: titlePill.height / 2 }
        Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: Theme.px(12)
            Icon {
                visible: root.titleIcon !== ""
                name: root.titleIcon
                size: Theme.px(26)
                tint: titlePill.activeFocus ? Theme.onFocus : Theme.heading
                anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                text: root.title
                font.pixelSize: Theme.px(26)
                color: titlePill.activeFocus ? Theme.onFocus : Theme.heading
                anchors.verticalCenter: parent.verticalCenter
            }
            Icon {
                visible: root.titleChevron
                name: "chevron-down"
                size: Theme.px(26)
                tint: titlePill.activeFocus ? Theme.onFocus : Theme.heading
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        Keys.onPressed: (event) => {
            if (Theme.isSelect(event.key)) {
                event.accepted = true
                root.titleActivated()
            }
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onPositionChanged: Theme.hoverFocus(titlePill)
            onClicked: { titlePill.forceActiveFocus(); root.titleActivated() }
        }
    }
    Row {
        id: actionRow
        anchors.right: clock.left
        anchors.rightMargin: Theme.px(20)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(16)
    }
    Label {
        id: clock
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        role: "clock"
        text: Clock.text
    }
}
