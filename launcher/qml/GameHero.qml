import QtQuick

// The focused game on the picture: its logo (the title as text when there is
// no logo) with the description underneath.
Column {
    id: root
    property string logo
    property string title
    property string description
    property real titleSize: Theme.px(112)

    spacing: Theme.px(26)

    GameLogo {
        id: logoImage
        maxWidth: Theme.px(760)
        maxHeight: Theme.px(200)
        source: root.logo
    }
    Label {
        visible: !logoImage.visible
        width: parent.width
        role: "hero"
        font.pixelSize: root.titleSize
        maximumLineCount: 1
        text: root.title
    }
    Label {
        visible: text !== ""
        width: Math.min(Theme.px(1000), parent.width)
        role: "body"
        font.pixelSize: Theme.px(28)
        lineHeight: 1.2
        wrapMode: Text.WordWrap
        maximumLineCount: 3
        text: root.description
    }
}
