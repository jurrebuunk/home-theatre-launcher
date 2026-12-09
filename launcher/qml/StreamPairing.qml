import QtQuick

// Pairing with a Moonlight host: the PIN to type on the host while
// moonlight-qt completes the handshake in the background.
FocusScope {
    id: root
    signal cancelled()
    signal retry()

    readonly property var p: Moonlight.pairing
    readonly property string stage: p.state || ""
    readonly property bool failed: stage === "failed"

    function focusDefault() {
        if (failed) retryButton.forceActiveFocus()
        else cancelButton.forceActiveFocus()
    }
    onFailedChanged: Qt.callLater(focusDefault)

    Column {
        anchors.centerIn: parent
        width: Theme.px(720)
        spacing: Theme.px(34)

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            role: "meta"
            text: "Pair new host"
        }
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            role: "display"
            font.pixelSize: Theme.px(72)
            text: root.p.name || ""
        }
        Rectangle {
            width: parent.width
            height: Theme.px(218)
            radius: Theme.radiusSheet
            color: Theme.sheet
            Label {
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: font.letterSpacing / 2
                role: "code"
                font.pixelSize: Theme.px(150)
                font.letterSpacing: Theme.px(150) * 0.3
                text: root.p.pin || ""
                color: root.failed ? Theme.faint : Theme.heading
            }
        }
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            role: "body"
            font.pixelSize: Theme.px(30)
            color: root.failed ? Theme.danger : Theme.text
            text: root.failed ? (root.p.error || "Pairing failed")
                : root.stage === "connecting" ? "Connecting to " + (root.p.name || "") + "…"
                : root.stage === "done" ? "Paired"
                : "Enter this PIN on the host"
        }
        Item {
            width: parent.width
            height: Theme.px(6)
            IndeterminateBar {
                width: parent.width
                visible: !root.failed && root.stage !== "done"
            }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.px(16)
            FlatButton {
                id: retryButton
                visible: root.failed
                text: "Try again"
                iconName: "refresh"
                onActivated: root.retry()
                KeyNavigation.right: cancelButton
            }
            FlatButton {
                id: cancelButton
                text: root.failed ? "Back" : "Cancel"
                onActivated: root.cancelled()
                KeyNavigation.left: retryButton.visible ? retryButton : null
            }
        }
    }
}
