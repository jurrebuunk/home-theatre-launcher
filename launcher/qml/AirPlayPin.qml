import QtQuick

// A new iPhone or iPad connecting over AirPlay: the 4-digit code to type on
// it, big in the middle. The device is remembered, so it asks only once.
// B (or Cancel) drops the device.
FocusScope {
    id: root
    property bool shown: false
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.focusMs } }
    onShownChanged: if (shown) Qt.callLater(() => cancel.forceActiveFocus())

    MouseArea { anchors.fill: parent }
    Rectangle {
        anchors.fill: parent
        color: Theme.bg
        opacity: 0.97
    }

    Column {
        anchors.centerIn: parent
        spacing: Theme.px(34)
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.px(34)
            Icon { name: "phone"; size: Theme.px(110); tint: Theme.accent; anchors.verticalCenter: parent.verticalCenter }
            Icon { name: "arrow-right"; size: Theme.px(48); tint: Theme.faint; anchors.verticalCenter: parent.verticalCenter }
            Icon { name: "tv"; size: Theme.px(110); tint: Theme.muted; anchors.verticalCenter: parent.verticalCenter }
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            role: "display"
            font.pixelSize: Theme.px(72)
            text: (AirPlay.device || "iPhone") + " wants to connect"
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Theme.px(720)
            height: pinText.implicitHeight + Theme.px(68)
            radius: Theme.radiusSheet
            color: Theme.bg
            Label {
                id: pinText
                anchors.centerIn: parent
                role: "code"
                font.pixelSize: Theme.px(150)
                font.letterSpacing: Theme.px(45)
                leftPadding: Theme.px(45)
                text: AirPlay.pin
                Accessible.name: "PIN " + AirPlay.pin.split("").join(" ")
            }
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            role: "body"
            font.pixelSize: Theme.px(30)
            text: "Type this code on the " + (AirPlay.device || "iPhone") + ". It won’t be asked again."
        }
        IndeterminateBar {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Theme.px(720)
            running: root.visible
        }
        FlatButton {
            id: cancel
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Cancel"
            iconName: "x"
            onActivated: AirPlay.disconnect()
        }
    }
    Keys.onPressed: (event) => {
        if (Theme.isBack(event.key)) {
            event.accepted = true
            AirPlay.disconnect()
        }
    }
}
