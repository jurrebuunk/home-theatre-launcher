import QtQuick

// Top-right status: search, Bluetooth (+ connected count), sound, network —
// each a round button that opens its menu — and the clock.
Row {
    id: root
    property alias bluetoothItem: btItem
    readonly property Item firstItem: searchItem
    property bool onPicture: true
    signal openSearch()
    signal openBluetooth()
    signal openNetwork()
    signal openSound()
    signal downPressed()

    spacing: Theme.px(6)
    height: Theme.px(56)

    component StatusButton: Item {
        id: button
        default property alias content: row.data
        property string label
        // Drawn as a pill even without focus (search).
        property bool pill: false
        signal activated()
        activeFocusOnTab: true
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: Math.max(height, row.implicitWidth + Theme.px(32))
        height: Theme.px(56)
        readonly property bool focused: activeFocus
        readonly property color fg: activeFocus ? Theme.onFocus : Theme.heading
        Accessible.name: label
        Accessible.role: Accessible.Button

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: button.activeFocus ? Theme.focusFill : button.pill ? Theme.raised : "transparent"
            opacity: button.activeFocus || !button.pill ? 1 : 0.85
        }
        FocusFrame { cornerRadius: button.height / 2 }
        Row {
            id: row
            anchors.centerIn: parent
            spacing: Theme.px(10)
        }
        Keys.onDownPressed: root.downPressed()
        Keys.onPressed: (event) => {
            if (Theme.isSelect(event.key)) {
                event.accepted = true
                button.activated()
            }
        }
        MouseArea {
            anchors.fill: parent
            onClicked: button.activated()
        }
    }

    StatusButton {
        id: searchItem
        label: "Search"
        pill: true
        KeyNavigation.right: btItem
        onActivated: root.openSearch()
        Icon {
            name: "search"
            size: Theme.px(30)
            tint: searchItem.fg
            anchors.verticalCenter: parent.verticalCenter
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            font.pixelSize: Theme.px(24)
            font.weight: Font.DemiBold
            rightPadding: Theme.px(6)
            color: searchItem.fg
            text: "Search apps"
        }
    }
    Item { width: Theme.px(18); height: 1 }
    StatusButton {
        id: btItem
        label: "Bluetooth"
        KeyNavigation.left: searchItem
        KeyNavigation.right: soundItem.visible ? soundItem : netItem
        onActivated: root.openBluetooth()
        Icon {
            name: Bt.hasAdapter ? "bluetooth" : "bluetooth-off"
            size: Theme.px(30)
            tint: btItem.focused ? Theme.onFocus : (Bt.powered ? Theme.heading : Theme.muted)
            anchors.verticalCenter: parent.verticalCenter
        }
        Label {
            role: "value"
            font.pixelSize: Theme.px(22)
            visible: Bt.connectedCount > 0
            text: Bt.connectedCount
            color: btItem.fg
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    StatusButton {
        id: soundItem
        label: "Sound"
        visible: Cfg.sound.enable
        KeyNavigation.left: btItem
        KeyNavigation.right: netItem
        onActivated: root.openSound()
        Icon {
            name: Sound.muted || !Sound.available ? "volume-off" : "volume"
            size: Theme.px(30)
            tint: soundItem.fg
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    StatusButton {
        id: netItem
        label: "Network"
        KeyNavigation.left: soundItem.visible ? soundItem : btItem
        onActivated: root.openNetwork()
        readonly property color tone: focused ? Theme.onFocus
            : Net.state === "online" ? Theme.heading
            : Net.state === "checking" ? Theme.muted
            : Net.reason === "nolink" ? Theme.danger : Theme.warning
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            size: Theme.px(30)
            name: Theme.networkIcon()
            tint: netItem.tone
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            role: "value"
            font.pixelSize: Theme.px(22)
            visible: Net.state !== "online"
            color: netItem.tone
            text: Net.state === "checking" ? "checking"
                : Net.reason === "nolink" ? "no cable" : "offline"
        }
    }
    Label {
        anchors.verticalCenter: parent.verticalCenter
        leftPadding: Theme.px(20)
        role: "clock"
        text: Clock.text
    }
}
