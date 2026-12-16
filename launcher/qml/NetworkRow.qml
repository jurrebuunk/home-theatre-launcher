import QtQuick

// One Wi-Fi network. Focusing the row expands it into its actions:
// Connect, or Disconnect / Forget for the active or a saved network.
FocusScope {
    id: root
    property string ssid
    property int bars
    property bool secured
    property bool active
    property bool saved
    signal upPressed()
    signal downPressed()
    signal connectRequested(string ssid)

    readonly property bool expanded: activeFocus
    readonly property bool working: Nm.connecting.ssid === ssid && Nm.connecting.stage === "working"
    readonly property bool hasError: Nm.connecting.ssid === ssid && Nm.connecting.stage === "error"

    width: parent ? parent.width : 0
    height: Theme.px(96) + (expanded ? actions.height + Theme.px(24) : 0)
            + (hasError ? errorText.height + Theme.px(12) : 0)
    Behavior on height { NumberAnimation { duration: Theme.focusMs; easing.type: Easing.OutCubic } }

    function focusFirst() { first.forceActiveFocus() }

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusCard
        color: Theme.raised
        border.color: root.expanded ? Theme.muted : "transparent"
        border.width: root.expanded ? Theme.line(2) : 0
    }

    Item {
        id: header
        width: parent.width
        height: Theme.px(96)
        // Click opens the row's actions (hover does not: rows would jump).
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: if (!root.activeFocus) root.focusFirst()
        }

        // Signal: all arcs dimmed, the received ones drawn on top.
        Item {
            id: signal
            anchors.left: parent.left
            anchors.leftMargin: Theme.px(26)
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.px(36)
            height: width
            Icon { name: "wifi"; size: parent.width; tint: Theme.lineColor }
            Icon { name: Theme.wifiIcon(root.bars); size: parent.width; tint: Theme.accent }
        }
        Column {
            anchors.left: signal.right
            anchors.leftMargin: Theme.px(22)
            anchors.right: status.left
            anchors.rightMargin: Theme.px(20)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(6)
            Label { width: parent.width; text: root.ssid }
            Label {
                visible: text !== ""
                width: parent.width
                role: "value"
                font.pixelSize: Theme.px(19)
                font.letterSpacing: Theme.px(19) * 0.06
                text: root.working ? "CONNECTING…"
                    : root.active ? "CONNECTED" + (Nm.details.kind === "wifi" && Nm.details.address ? " · " + Nm.details.address : "")
                    : root.saved ? "SAVED" : ""
                color: root.active ? Theme.accent : Theme.muted
            }
        }
        Row {
            id: status
            anchors.right: parent.right
            anchors.rightMargin: Theme.px(26)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(20)
            Icon {
                visible: root.secured
                name: "lock"
                size: Theme.px(28)
                tint: Theme.muted
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    Row {
        id: actions
        visible: root.expanded
        anchors.top: header.bottom
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(84)
        spacing: Theme.px(12)

        FlatButton {
            id: first
            compact: true
            rest: Theme.lineColor
            focus: true
            enabled: !root.working
            text: root.active ? "Disconnect" : "Connect"
            iconName: "link"
            onActivated: root.active ? Nm.disconnectWifi() : root.connectRequested(root.ssid)
            KeyNavigation.right: root.saved ? forget : null
        }
        FlatButton {
            id: forget
            visible: root.saved
            compact: true
            rest: Theme.lineColor
            text: "Forget"
            iconName: "trash"
            danger: true
            onActivated: Nm.forget(root.ssid)
            KeyNavigation.left: first
        }
    }

    Label {
        id: errorText
        visible: root.hasError
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.px(14)
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(84)
        role: "body"
        font.pixelSize: Theme.px(22)
        color: Theme.danger
        text: Nm.connecting.message || ""
    }

    Keys.onUpPressed: root.upPressed()
    Keys.onDownPressed: root.downPressed()
}
