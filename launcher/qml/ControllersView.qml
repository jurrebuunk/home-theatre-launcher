import QtQuick

// Controllers sheet: connected controllers in player order (lights,
// battery) and the controller options.
FocusScope {
    id: root
    signal closeRequested()
    function focusDefault() {
        (players.count > 0 ? players.itemAt(0) : swapRow).forceActiveFocus()
    }
    function rows() {
        const r = []
        for (let i = 0; i < players.count; ++i) r.push(players.itemAt(i))
        r.push(swapRow)
        if (mouseRow.visible) r.push(mouseRow)
        return r
    }
    function move(item, d) {
        const r = rows()
        const i = r.indexOf(item) + d
        if (i >= 0 && i < r.length) r[i].forceActiveFocus()
        else if (i < 0) sheet.backItem.forceActiveFocus()
    }

    Sheet {
        id: sheet
        focus: true
        title: "Controllers"
        onBackRequested: root.closeRequested()

        Flickable {
            FastWheel {}
            anchors.fill: parent
            contentHeight: column.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: column
                width: parent.width
                spacing: Theme.px(12)
                Label { role: "body"; font.pixelSize: Theme.px(22); color: Theme.muted; text: "Players" }
                Label {
                    visible: Input.controllers.length === 0
                    role: "body"; color: Theme.faint
                    text: "No controllers connected"
                }
                Repeater {
                    id: players
                    model: Input.controllers
                    OverlayButton {
                        id: row
                        required property var modelData
                        readonly property int battery: modelData.address ? Bt.batteryForAddress(modelData.address) : -1
                        iconName: modelData.wiiRemote ? "wii-remote" : "gamepad"
                        text: modelData.name
                        subtitle: "Player " + modelData.player
                        Keys.onUpPressed: root.move(row, -1)
                        Keys.onDownPressed: root.move(row, 1)
                        PlayerLeds {
                            anchors.verticalCenter: parent.verticalCenter
                            player: row.modelData.player
                            lit: row.activeFocus ? Theme.onFocus : Theme.accent
                            dim: row.activeFocus ? Qt.rgba(0, 0, 0, 0.2) : Theme.lineColor
                        }
                        BatteryValue {
                            anchors.verticalCenter: parent.verticalCenter
                            percent: row.battery
                            tint: row.activeFocus ? Theme.onFocus : Theme.heading
                        }
                    }
                }
                Item { width: 1; height: Theme.px(8) }
                Label { role: "body"; font.pixelSize: Theme.px(22); color: Theme.muted; text: "Options" }
                OverlayButton {
                    id: swapRow
                    iconName: "swap"
                    text: "Swap A / B buttons"
                    subtitle: "Menus and game streaming"
                    Keys.onUpPressed: root.move(swapRow, -1)
                    Keys.onDownPressed: root.move(swapRow, 1)
                    onActivated: Prefs.swapAB = !Prefs.swapAB
                    Toggle { anchors.verticalCenter: parent.verticalCenter; checked: Prefs.swapAB; inverted: swapRow.activeFocus }
                }
                OverlayButton {
                    id: mouseRow
                    visible: !!Cfg.apps.find(a => a.type === "moonlight")
                    iconName: "mouse"
                    text: "Use controller as mouse"
                    subtitle: "Game streaming · from the next stream"
                    Keys.onUpPressed: root.move(mouseRow, -1)
                    onActivated: Prefs.gamepadMouse = !Prefs.gamepadMouse
                    Toggle { anchors.verticalCenter: parent.verticalCenter; checked: Prefs.gamepadMouse; inverted: mouseRow.activeFocus }
                }
            }
        }
    }
}
