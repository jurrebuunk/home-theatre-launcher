import QtQuick

// Stream sheet: resolution, frame rate, bitrate and the on-screen
// statistics for game streaming. They apply from the next connection;
// Reconnect restarts the stream with them now.
FocusScope {
    id: root
    signal closeRequested()
    readonly property var s: Prefs.stream
    readonly property int bitrate: s.bitrate || 0 // kbps, 0 = Moonlight's default
    function focusDefault() { resolution.itemAt(0).forceActiveFocus() }
    function setBitrate(d) {
        // 0 (auto), then 5 … 150 Mb/s in steps of 5
        let mbps = Math.round(bitrate / 1000)
        mbps = mbps === 0 && d > 0 ? 20 : mbps + 5 * d
        Prefs.setStream("bitrate", mbps < 5 ? 0 : Math.min(150, mbps) * 1000)
    }

    Sheet {
        id: sheet
        focus: true
        title: "Stream"
        onBackRequested: root.closeRequested()
        hints: [{ a: "select", t: "Select" }, { a: "back", t: "Back" }]
        actions: FlatButton {
            id: reconnect
            compact: true
            iconName: "sync"
            text: "Reconnect"
            enabled: !!Life.session.host
            KeyNavigation.left: sheet.backItem
            Keys.onDownPressed: root.focusDefault()
            onActivated: Moonlight.reconnect()
        }

        Column {
            width: parent.width
            spacing: Theme.px(14)
            Label { role: "body"; font.pixelSize: Theme.px(22); color: Theme.muted; text: "Resolution" }
            Segmented {
                id: resolution
                mono: true
                options: [{ value: "", text: "Auto" }, { value: "720", text: "720p" }, { value: "1080", text: "1080p" },
                          { value: "1440", text: "1440p" }, { value: "4K", text: "4K" }]
                current: root.s.resolution || ""
                onChosen: (v) => Prefs.setStream("resolution", v)
                Keys.onUpPressed: reconnect.forceActiveFocus()
                Keys.onDownPressed: fps.itemAt(0).forceActiveFocus()
            }
            Item { width: 1; height: Theme.px(4) }
            Label { role: "body"; font.pixelSize: Theme.px(22); color: Theme.muted; text: "Frame rate" }
            Segmented {
                id: fps
                mono: true
                options: [{ value: "0", text: "Auto" }, { value: "30", text: "30" }, { value: "60", text: "60" }, { value: "120", text: "120" }]
                current: String(root.s.fps || 0)
                onChosen: (v) => Prefs.setStream("fps", parseInt(v))
                Keys.onUpPressed: resolution.itemAt(0).forceActiveFocus()
                Keys.onDownPressed: bitrateRow.forceActiveFocus()
            }
            Item { width: 1; height: Theme.px(4) }
            Label { role: "body"; font.pixelSize: Theme.px(22); color: Theme.muted; text: "Bitrate" }
            OverlayButton {
                id: bitrateRow
                iconName: "stats"
                text: root.bitrate > 0 ? Math.round(root.bitrate / 1000) + " Mb/s" : "Automatic"
                subtitle: "Left / right to change"
                KeyNavigation.up: fps.itemAt(0)
                KeyNavigation.down: statsRow
                Keys.onLeftPressed: root.setBitrate(-1)
                Keys.onRightPressed: root.setBitrate(1)
                onActivated: root.setBitrate(1)
                Row {
                    spacing: Theme.px(10)
                    anchors.verticalCenter: parent.verticalCenter
                    RoundButton { iconName: "minus"; label: "Lower"; width: Theme.px(48); onActivated: root.setBitrate(-1); activeFocusOnTab: false }
                    RoundButton { iconName: "plus"; label: "Higher"; width: Theme.px(48); onActivated: root.setBitrate(1); activeFocusOnTab: false }
                }
            }
            OverlayButton {
                id: statsRow
                iconName: "monitor"
                text: "Show statistics on screen"
                subtitle: "Latency, decode time, dropped frames"
                KeyNavigation.up: bitrateRow
                onActivated: Prefs.setStream("overlay", !root.s.overlay)
                Toggle { anchors.verticalCenter: parent.verticalCenter; checked: !!root.s.overlay; inverted: statsRow.activeFocus }
            }
            Label {
                topPadding: Theme.px(6)
                role: "body"
                font.pixelSize: Theme.px(22)
                color: Theme.muted
                text: "Changes apply when you reconnect."
            }
        }
    }
}
