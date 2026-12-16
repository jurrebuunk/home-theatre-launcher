import QtQuick

// Player slots of a local multiplayer console (Wii Remotes): who plays as
// which player, with lights and battery; empty slots wait for a remote.
FocusScope {
    id: root
    property string title: "Players"
    property int slotCount: 4
    signal closeRequested()
    signal pairRequested()
    function focusDefault() { (slots.itemAt(0) || sheet.backItem).forceActiveFocus() }

    Sheet {
        id: sheet
        focus: true
        title: root.title
        onBackRequested: root.closeRequested()
        actions: FlatButton {
            compact: true
            iconName: "bluetooth"
            text: "Pair"
            KeyNavigation.left: sheet.backItem
            Keys.onDownPressed: root.focusDefault()
            onActivated: root.pairRequested()
        }

        Column {
            width: parent.width
            spacing: Theme.px(14)
            Repeater {
                id: slots
                model: root.slotCount
                Item {
                    id: slot
                    required property int index
                    readonly property var c: Input.controllers.find(x => x.player === index + 1) || null
                    readonly property bool empty: c === null
                    readonly property int battery: c && c.address ? Bt.batteryForAddress(c.address) : -1
                    readonly property bool lit: activeFocus
                    readonly property color fg: lit ? Theme.onFocus : empty ? Theme.muted : Theme.heading
                    activeFocusOnTab: true
                    width: parent.width
                    height: Theme.px(128)
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusCard
                        color: slot.lit ? Theme.focusFill : slot.empty ? "transparent" : Theme.raised
                        border.color: slot.empty && !slot.lit ? Theme.lineColor : "transparent"
                        border.width: slot.empty ? Theme.line(2) : 0
                    }
                    FocusFrame {}
                    Column {
                        id: badge
                        x: Theme.px(28)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.px(120)
                        spacing: Theme.px(10)
                        Label {
                            role: "meta"
                            font.pixelSize: Theme.px(22)
                            color: slot.lit ? Theme.onFocus : Theme.muted
                            text: "Player " + (slot.index + 1)
                        }
                        PlayerLeds {
                            player: slot.empty ? 0 : slot.index + 1
                            lit: slot.lit ? Theme.onFocus : Theme.accent
                            dim: slot.lit ? Qt.rgba(0, 0, 0, 0.25) : Theme.lineColor
                        }
                    }
                    Icon {
                        id: kind
                        anchors.left: badge.right
                        anchors.leftMargin: Theme.px(22)
                        anchors.verticalCenter: parent.verticalCenter
                        name: slot.empty ? "plus" : slot.c.wiiRemote ? "wii-remote" : "gamepad"
                        size: Theme.px(48)
                        tint: slot.lit ? Theme.onFocus : slot.empty ? Theme.faint : Theme.accent
                    }
                    Column {
                        anchors.left: kind.right
                        anchors.leftMargin: Theme.px(22)
                        anchors.right: bat.left
                        anchors.rightMargin: Theme.px(20)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(10)
                        Label {
                            width: parent.width
                            font.pixelSize: Theme.px(30)
                            font.weight: slot.empty ? Font.Normal : Font.DemiBold
                            color: slot.fg
                            text: slot.empty ? "Press 1 + 2 on a Wii Remote" : slot.c.name
                        }
                        Rectangle {
                            visible: !slot.empty
                            height: Theme.px(32)
                            width: chip.implicitWidth + Theme.px(28)
                            radius: height / 2
                            color: slot.lit ? Qt.rgba(0, 0, 0, 0.12) : Theme.lineColor
                            Label {
                                id: chip
                                anchors.centerIn: parent
                                font.pixelSize: Theme.px(19)
                                color: slot.fg
                                text: slot.c && slot.c.address ? "Bluetooth" : "Wired"
                            }
                        }
                    }
                    BatteryValue {
                        id: bat
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.px(28)
                        anchors.verticalCenter: parent.verticalCenter
                        percent: slot.battery
                        tint: slot.lit ? Theme.onFocus : Theme.heading
                    }
                    IndeterminateBar {
                        visible: slot.empty && Bt.discovering
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Theme.px(2)
                        height: Theme.px(4)
                        segmentColor: Theme.accent
                    }
                    KeyNavigation.up: index > 0 ? slots.itemAt(index - 1) : sheet.backItem
                    KeyNavigation.down: index < slots.count - 1 ? slots.itemAt(index + 1) : null
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: slot.empty ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onPositionChanged: Theme.hoverFocus(slot)
                        onClicked: { slot.forceActiveFocus(); if (slot.empty) root.pairRequested() }
                    }
                    Keys.onPressed: (event) => {
                        if (Theme.isSelect(event.key) && slot.empty) {
                            event.accepted = true
                            root.pairRequested()
                        }
                    }
                }
            }
        }
    }
}
