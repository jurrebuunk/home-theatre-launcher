import QtQuick

// A row of choice pills: the current one is filled with the accent, focus
// fills with the heading colour and rings. `mono` for values (720p, 60).
Row {
    id: root
    property var options: []      // [{ value, text, icon? }]
    property string current
    property bool followFocus: false // choose as soon as focus moves (tabs)
    property bool mono: false
    property real optionWidth: 0
    property alias firstItem: repeater.firstItem
    signal chosen(string value)

    spacing: Theme.px(12)
    function itemAt(i) { return repeater.itemAt(i) }

    Repeater {
        id: repeater
        property Item firstItem: count > 0 ? itemAt(0) : null
        model: root.options
        Item {
            id: option
            activeFocusOnTab: true
            width: root.optionWidth > 0 ? root.optionWidth : content.implicitWidth + Theme.px(56)
            onActiveFocusChanged: if (activeFocus && root.followFocus && !isCurrent) root.chosen(modelData.value)
            height: Theme.px(64)
            readonly property bool isCurrent: String(modelData.value) === String(root.current)
            readonly property color fg: option.activeFocus || option.isCurrent ? Theme.onFocus : Theme.heading
            KeyNavigation.left: index > 0 ? repeater.itemAt(index - 1) : null
            KeyNavigation.right: index < repeater.count - 1 ? repeater.itemAt(index + 1) : null

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: option.activeFocus ? Theme.focusFill : option.isCurrent ? Theme.accent : Theme.raised
            }
            FocusFrame { cornerRadius: option.height / 2 }
            Row {
                id: content
                anchors.centerIn: parent
                spacing: Theme.px(12)
                Icon {
                    visible: !!modelData.icon
                    anchors.verticalCenter: parent.verticalCenter
                    name: modelData.icon || ""
                    size: Theme.px(26)
                    tint: option.fg
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    role: root.mono ? "value" : "item"
                    font.pixelSize: Theme.px(24)
                    font.weight: option.isCurrent || option.activeFocus ? Font.DemiBold : Font.Medium
                    text: modelData.text
                    color: option.fg
                }
            }
            Keys.onPressed: (event) => {
                if (Theme.isSelect(event.key)) {
                    event.accepted = true
                    root.chosen(modelData.value)
                }
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onPositionChanged: Theme.hoverFocus(option)
                onClicked: { option.forceActiveFocus(); root.chosen(modelData.value) }
            }
        }
    }
}
