import QtQuick

// One Bluetooth device as a rounded card. Focusing it opens its actions:
// paired → Connect/Disconnect, Trust/Untrust, Forget; nearby → Pair.
FocusScope {
    id: root
    property string path
    property string name
    property string kind
    property bool connected
    property bool trusted
    property bool paired
    property bool busy
    property int battery: -1
    signal upPressed()
    signal downPressed()
    signal forgetRequested(string path, string name)

    readonly property bool expanded: activeFocus
    readonly property bool hasError: Bt.errorPath === path && Bt.lastError !== ""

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
        clip: true

        Icon {
            id: kindIcon
            anchors.left: parent.left
            anchors.leftMargin: Theme.px(26)
            anchors.verticalCenter: parent.verticalCenter
            name: Theme.deviceIcon(root.kind)
            size: Theme.px(36)
            tint: root.paired ? Theme.accent : Theme.muted
        }
        Column {
            anchors.left: kindIcon.right
            anchors.leftMargin: Theme.px(22)
            anchors.right: status.left
            anchors.rightMargin: Theme.px(20)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(6)
            Label {
                width: parent.width
                text: root.name
                color: root.paired ? Theme.heading : Theme.muted
            }
            Label {
                visible: text !== ""
                width: parent.width
                role: "value"
                font.pixelSize: Theme.px(19)
                font.letterSpacing: Theme.px(19) * 0.06
                text: root.busy ? "WORKING…"
                    : !root.paired ? ""
                    : (root.connected ? "CONNECTED" : "NOT CONNECTED") + (root.trusted ? " · TRUSTED" : "")
                color: root.connected ? Theme.accent : Theme.muted
            }
        }
        Row {
            id: status
            anchors.right: parent.right
            anchors.rightMargin: Theme.px(26)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(24)
            BatteryValue {
                anchors.verticalCenter: parent.verticalCenter
                percent: root.connected ? root.battery : -1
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
            text: !root.paired ? "Pair" : root.connected ? "Disconnect" : "Connect"
            iconName: !root.paired ? "bluetooth" : "link"
            onActivated: !root.paired ? Bt.pair(root.path)
                       : root.connected ? Bt.disconnectDevice(root.path) : Bt.connectDevice(root.path)
            KeyNavigation.right: root.paired ? trust : null
        }
        FlatButton {
            id: trust
            visible: root.paired
            compact: true
            rest: Theme.lineColor
            text: root.trusted ? "Untrust" : "Trust"
            iconName: "shield-check"
            onActivated: Bt.setTrusted(root.path, !root.trusted)
            KeyNavigation.left: first
            KeyNavigation.right: forget
        }
        FlatButton {
            id: forget
            visible: root.paired
            compact: true
            rest: Theme.lineColor
            danger: true
            text: "Forget"
            iconName: "trash"
            onActivated: root.forgetRequested(root.path, root.name)
            KeyNavigation.left: trust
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
        text: Bt.lastError
    }

    Keys.onUpPressed: root.upPressed()
    Keys.onDownPressed: root.downPressed()
}
