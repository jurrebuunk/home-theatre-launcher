import QtQuick

// A question over home or a library: "Start Harbor Kart?" (another game
// closes first) or "Close Ember Coast?" (from its card). What happens, then
// the action (focused) and Cancel.
FocusScope {
    id: root
    property string title
    property string text
    property string confirmText
    property string confirmIcon: "play"
    property bool danger: false
    signal confirmed()
    signal cancelled()

    anchors.fill: parent
    function focusDefault() { confirm.forceActiveFocus() }

    Rectangle {
        anchors.fill: parent
        color: Theme.scrim
        opacity: 0.6
    }
    Sheet {
        focus: true
        visible: root.visible
        sheetWidth: Theme.px(780)
        backButton: false
        title: root.title
        hints: [{ a: "select", t: "Select" }, { a: "back", t: "Cancel" }]
        onBackRequested: root.cancelled()
        Column {
            width: parent.width
            spacing: Theme.px(30)
            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                role: "body"
                font.pixelSize: Theme.px(28)
                text: root.text
            }
            Column {
                width: parent.width
                spacing: Theme.px(14)
                FlatButton {
                    id: confirm
                    width: parent.width
                    height: Theme.px(76)
                    text: root.confirmText
                    iconName: root.confirmIcon
                    danger: root.danger
                    KeyNavigation.down: cancel
                    onActivated: root.confirmed()
                }
                FlatButton {
                    id: cancel
                    width: parent.width
                    height: Theme.px(76)
                    text: "Cancel"
                    KeyNavigation.up: confirm
                    onActivated: root.cancelled()
                }
            }
        }
    }
    Keys.onPressed: (event) => {
        if (Theme.isBack(event.key)) {
            event.accepted = true
            root.cancelled()
        }
    }
}
