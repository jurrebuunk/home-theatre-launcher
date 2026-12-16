import QtQuick

// Pill action button. Focused: heading fill, dark text, focus ring.
// `primary` keeps the heading fill without focus (the one obvious action on a
// picture); `danger` tints the label; `onPicture` uses the translucent fill
// for buttons that sit straight on artwork.
Item {
    id: root
    property string text
    property string iconName
    property bool compact: false
    property bool primary: false
    property bool danger: false
    property bool onPicture: false
    property color rest: Theme.raised   // fill without focus (lighter inside a raised card)
    signal activated()

    activeFocusOnTab: true
    implicitHeight: Theme.px(compact ? 60 : 72)
    implicitWidth: content.implicitWidth + Theme.px(compact ? 52 : 72)
    width: implicitWidth
    height: implicitHeight

    readonly property bool lit: activeFocus || primary
    readonly property color fg: lit ? Theme.onFocus
                               : !enabled ? Theme.faint
                               : danger ? Theme.danger : Theme.heading

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.lit ? Theme.focusFill : root.onPicture ? Theme.onPicture : root.rest
    }
    FocusFrame { cornerRadius: root.height / 2 }

    Row {
        id: content
        anchors.centerIn: parent
        spacing: Theme.px(12)
        Icon {
            visible: root.iconName !== ""
            name: root.iconName
            tint: root.fg
            size: Theme.px(compact ? 24 : 28)
            anchors.verticalCenter: parent.verticalCenter
        }
        Label {
            text: root.text
            color: root.fg
            font.pixelSize: Theme.px(compact ? 24 : 26)
            font.weight: root.lit ? Font.DemiBold : Font.Medium
            anchors.verticalCenter: parent.verticalCenter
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
