import QtQuick

// Round icon-only button (back, add) of a sheet header or on a picture.
Item {
    id: root
    property string iconName: "chevron-left"
    property bool onPicture: false
    property string label
    signal activated()

    activeFocusOnTab: true
    width: Theme.px(60)
    height: width
    Accessible.name: label
    Accessible.role: Accessible.Button

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: root.activeFocus ? Theme.focusFill : root.onPicture ? Theme.onPicture : Theme.raised
    }
    FocusFrame { cornerRadius: root.width / 2 }
    Icon {
        anchors.centerIn: parent
        name: root.iconName
        size: Theme.px(30)
        tint: root.activeFocus ? Theme.onFocus : Theme.heading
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
