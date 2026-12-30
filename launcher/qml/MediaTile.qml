import QtQuick

// A picture, video, folder or other file in a Files grid: a 3:2 thumbnail
// with rounded corners (cut out against the page's solid colour), a Live or
// video badge, and the focus ring. Other files are greyed out and never take
// focus: they show what is in a folder but do not open.
Item {
    id: root
    property var entry: ({})
    property bool focused: false
    property bool showName: false
    property color background: Theme.bg
    readonly property string kind: entry.kind || "image"
    readonly property bool media: kind === "image" || kind === "video"
    readonly property real cardRadius: Theme.px(14)
    signal activated()
    signal hovered()

    implicitHeight: card.height + (showName ? nameLabel.height + Theme.px(10) : 0)
    z: focused ? 2 : 0
    opacity: kind === "other" ? 0.6 : 1

    Item {
        id: card
        width: parent.width
        height: Math.round(width * 2 / 3)
        scale: root.focused ? 1.06 : 1
        Behavior on scale { NumberAnimation { duration: Theme.focusMs; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            radius: root.cardRadius
            color: root.kind === "other" ? Theme.card : Theme.raised
        }
        Image {
            id: pic
            anchors.fill: parent
            visible: root.media
            source: root.media && root.entry.path ? Files.thumb(root.entry.path) : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
        }
        // Rounds the picture's corners on the solid page without a shader.
        Rectangle {
            visible: root.media
            anchors.fill: parent
            anchors.margins: -Theme.px(8)
            radius: root.cardRadius + Theme.px(8)
            color: "transparent"
            border.width: Theme.px(8)
            border.color: root.background
        }
        Column {
            visible: !root.media
            anchors.centerIn: parent
            spacing: Theme.px(8)
            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: root.kind === "folder" ? "folder" : "file"
                size: Theme.px(root.kind === "folder" ? 72 : 56)
                tint: root.kind === "folder" ? (root.focused ? Theme.heading : Theme.accent) : Theme.faint
            }
            Label {
                visible: root.kind === "other"
                anchors.horizontalCenter: parent.horizontalCenter
                font.pixelSize: Theme.px(22)
                font.weight: Font.DemiBold
                color: Theme.faint
                text: {
                    const n = root.entry.name || ""
                    const dot = n.lastIndexOf(".")
                    return dot > 0 ? n.substring(dot + 1).toUpperCase() : ""
                }
            }
        }
        // Live Photo / video badge.
        Rectangle {
            visible: root.media && (root.entry.live || root.kind === "video")
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: Theme.px(10)
            height: Theme.px(32)
            width: badgeRow.width + Theme.px(root.entry.live ? 20 : 14)
            radius: height / 2
            color: Qt.rgba(0.106, 0.094, 0.094, 0.82)
            Row {
                id: badgeRow
                anchors.centerIn: parent
                spacing: Theme.px(6)
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: root.kind === "video" ? "play" : "live"
                    size: Theme.px(20)
                    tint: Theme.heading
                }
                Label {
                    visible: !!root.entry.live
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: Theme.px(17)
                    font.weight: Font.DemiBold
                    color: Theme.heading
                    text: "Live"
                }
            }
        }
        FocusFrame {
            shown: root.focused
            cornerRadius: root.cardRadius
        }
    }
    Label {
        id: nameLabel
        visible: root.showName
        anchors.top: card.bottom
        anchors.topMargin: Theme.px(10)
        width: parent.width
        elide: Text.ElideRight
        font.pixelSize: Theme.px(22)
        color: root.focused ? Theme.heading : Theme.muted
        text: root.entry.name || ""
    }
    MouseArea {
        anchors.fill: parent
        enabled: root.kind !== "other"
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: if (Theme.pointerMoved()) root.hovered()
        onClicked: root.activated()
    }
}
