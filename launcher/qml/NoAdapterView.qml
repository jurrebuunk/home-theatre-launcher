import QtQuick

// Bluetooth sheet without an adapter (or without BlueZ).
FocusScope {
    id: root
    property bool unavailable: false
    property color backdrop: "transparent" // unused, kept for callers
    signal closeRequested()

    function focusDefault() { retry.forceActiveFocus() }

    Sheet {
        title: "Bluetooth"
        focus: true
        onBackRequested: root.closeRequested()
        Column {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -Theme.px(40)
            width: parent.width
            spacing: Theme.px(28)
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.px(140)
                height: width
                Rectangle { anchors.fill: parent; radius: width / 2; color: Theme.raised }
                Icon { anchors.centerIn: parent; name: "bluetooth-off"; size: Theme.px(64); tint: Theme.muted }
                Rectangle {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    width: Theme.px(44); height: width; radius: width / 2
                    color: Theme.danger
                    Icon { anchors.centerIn: parent; name: "x"; size: Theme.px(28); tint: Theme.onFocus }
                }
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                font.pixelSize: Theme.px(44)
                font.weight: Font.DemiBold
                text: root.unavailable ? "Bluetooth service unavailable" : "No Bluetooth adapter"
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "body"
                color: Theme.muted
                text: "Wired controllers and keyboards still work."
            }
            FlatButton {
                id: retry
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Check again"
                iconName: "refresh"
                onActivated: Bt.retry()
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "value"
                color: Theme.muted
                text: root.unavailable ? "org.bluez · not running" : "org.bluez · 0 adapters"
            }
        }
    }
}
