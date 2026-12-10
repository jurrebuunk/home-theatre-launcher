import QtQuick

// The focused game on the picture: its logo large on the left (the title as
// text when there is no logo) and the description beside it on the right.
Item {
    id: root
    property string logo
    property string title
    property string description
    property real titleSize: Theme.px(104)
    readonly property real leftWidth: Theme.px(760)

    implicitHeight: Theme.px(300)

    Item {
        id: left
        width: root.leftWidth
        height: parent.height
        GameLogo {
            id: logoImage
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            maxWidth: left.width
            maxHeight: left.height
            source: root.logo
        }
        Label {
            visible: !logoImage.visible
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            role: "hero"
            font.pixelSize: root.titleSize
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            text: root.title
        }
    }
    Label {
        visible: text !== ""
        anchors.left: left.right
        anchors.leftMargin: Theme.px(72)
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        role: "body"
        font.pixelSize: Theme.px(28)
        lineHeight: 1.25
        wrapMode: Text.WordWrap
        maximumLineCount: 6
        text: root.description
    }
}
