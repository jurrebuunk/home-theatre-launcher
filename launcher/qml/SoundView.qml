import QtQuick

// Sound sheet: volume of the current output (Left / Right, Select mutes) and
// the outputs (TV, speakers, Bluetooth headphones). Selecting an output
// makes it the default; playing audio follows it.
FocusScope {
    id: root
    property bool compact: true // always a sheet now; kept for callers
    signal closeRequested()

    function focusDefault() { (Sound.available ? volumeRow : sheet.backItem).forceActiveFocus() }
    function close() { closeRequested() }

    Sheet {
        id: sheet
        focus: true
        title: "Sound"
        onBackRequested: root.close()
        hints: [{ a: "select", t: volumeRow.activeFocus ? "Mute" : "Use" }, { a: "back", t: "Back" }]
               .concat(Cfg.sound.volumeKeys ? [{ a: "volumeDown", b: "volumeUp", t: "Volume" }] : [])

        Column {
            width: parent.width
            spacing: Theme.px(12)

            Label {
                visible: !Sound.available
                role: "body"
                color: Theme.faint
                text: "No sound server (PipeWire) is running"
            }

            // Volume card: icon, bar, value.
            Item {
                id: volumeRow
                visible: Sound.available
                activeFocusOnTab: true
                width: parent.width
                height: Theme.px(96)
                readonly property bool lit: activeFocus
                readonly property color fg: lit ? Theme.onFocus : Theme.heading
                Rectangle { anchors.fill: parent; radius: Theme.radiusCard; color: volumeRow.lit ? Theme.focusFill : Theme.raised }
                FocusFrame {}
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onPositionChanged: Theme.hoverFocus(volumeRow)
                    onClicked: volumeRow.forceActiveFocus()
                }
                Icon {
                    id: volIcon
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.px(26)
                    anchors.verticalCenter: parent.verticalCenter
                    name: Sound.muted ? "volume-off" : "volume"
                    size: Theme.px(36)
                    tint: volumeRow.lit ? Theme.onFocus : Theme.accent
                    MouseArea { anchors.fill: parent; onClicked: Sound.toggleMute() }
                }
                Rectangle {
                    id: track
                    anchors.left: volIcon.right
                    anchors.leftMargin: Theme.px(26)
                    anchors.right: value.left
                    anchors.rightMargin: Theme.px(26)
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.px(10)
                    radius: height / 2
                    color: volumeRow.lit ? Qt.rgba(0.106, 0.094, 0.094, 0.2) : Theme.lineColor
                    Rectangle {
                        height: parent.height
                        radius: height / 2
                        width: Sound.muted ? 0 : parent.width * Math.min(1, Sound.volume / Math.max(1, Sound.maxVolume))
                        color: volumeRow.lit ? Theme.onFocus : Theme.accent
                        Behavior on width { NumberAnimation { duration: Theme.focusMs } }
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -Theme.px(20)
                        onClicked: (m) => Sound.setVolume(Math.round(Sound.maxVolume * Math.max(0, Math.min(1, (m.x - Theme.px(20)) / track.width))))
                    }
                }
                Label {
                    id: value
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.px(26)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.px(110)
                    horizontalAlignment: Text.AlignRight
                    role: "value"
                    font.pixelSize: Theme.px(28)
                    text: Sound.muted ? "—" : Sound.volume
                    color: volumeRow.fg
                }
                Keys.onLeftPressed: Sound.step(-1)
                Keys.onRightPressed: Sound.step(1)
                Keys.onUpPressed: sheet.backItem.forceActiveFocus()
                Keys.onDownPressed: outputs.count > 0 && outputs.itemAt(0).forceActiveFocus()
                Keys.onPressed: (event) => {
                    if (Theme.isSelect(event.key)) {
                        event.accepted = true
                        Sound.toggleMute()
                    }
                }
            }

            Item { width: 1; height: Theme.px(8) }
            Label {
                visible: Sound.available
                role: "body"
                font.pixelSize: Theme.px(22)
                color: Theme.muted
                text: "Output"
            }
            Repeater {
                id: outputs
                model: Sound.outputs
                OverlayButton {
                    id: row
                    iconName: Theme.soundIcon(modelData.kind)
                    text: modelData.label
                    subtitle: modelData.bluetooth ? "Bluetooth" : ""
                    KeyNavigation.up: index > 0 ? outputs.itemAt(index - 1) : volumeRow
                    KeyNavigation.down: index < outputs.count - 1 ? outputs.itemAt(index + 1) : null
                    onActivated: Sound.setOutput(modelData.name)
                    BatteryValue {
                        anchors.verticalCenter: parent.verticalCenter
                        percent: modelData.battery
                        showPercent: percent >= 0
                        tint: row.activeFocus ? Theme.onFocus : Theme.heading
                    }
                    Icon {
                        visible: modelData.current
                        anchors.verticalCenter: parent.verticalCenter
                        name: "check"
                        size: Theme.px(32)
                        tint: row.activeFocus ? Theme.onFocus : Theme.accent
                    }
                }
            }
        }
    }
}
