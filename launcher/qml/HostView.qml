import QtQuick

// Host sheet: the PC this stream comes from, its other games (switching
// quits the current one on the host first) and the way to other hosts.
FocusScope {
    id: root
    signal closeRequested()
    signal otherHostsRequested()
    readonly property var host: Moonlight.hosts.find(h => h.uuid === Life.session.host) || ({})
    readonly property var others: Moonlight.apps.filter(a => a.id !== Life.session.appId)
    readonly property var otherHosts: Moonlight.hosts.filter(h => h.uuid !== Life.session.host)
    function focusDefault() { (apps.itemAt(0) || otherRow).forceActiveFocus() }
    Component.onCompleted: Moonlight.selectHost(Life.session.host || "")

    Sheet {
        id: sheet
        focus: true
        title: "Host"
        onBackRequested: root.closeRequested()

        Flickable {
            FastWheel {}
            id: list
            anchors.fill: parent
            contentHeight: column.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: column
                width: parent.width
                spacing: Theme.px(12)
                Row {
                    spacing: Theme.px(20)
                    bottomPadding: Theme.px(10)
                    Icon { name: "monitor"; size: Theme.px(48); tint: Theme.accent; anchors.verticalCenter: parent.verticalCenter }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(6)
                        Label { font.pixelSize: Theme.px(36); font.weight: Font.DemiBold; text: Life.session.hostName || "" }
                        Label {
                            role: "meta"; font.pixelSize: Theme.px(19); color: Theme.muted
                            text: [root.host.address, root.host.state].filter(x => !!x).join(" · ")
                        }
                    }
                }
                Label { role: "body"; font.pixelSize: Theme.px(22); color: Theme.muted; text: "Switch to" }
                Repeater {
                    id: apps
                    model: root.others
                    OverlayButton {
                        id: row
                        required property var modelData
                        required property int index
                        text: modelData.name
                        rowHeight: Theme.px(84)
                        iconName: modelData.running ? "play" : ""
                        KeyNavigation.up: index > 0 ? apps.itemAt(index - 1) : sheet.backItem
                        KeyNavigation.down: index < apps.count - 1 ? apps.itemAt(index + 1) : otherRow
                        onActiveFocusChanged: if (activeFocus && !Theme.pointerMoved()) list.contentY = Math.max(0, Math.min(y - list.height / 2, list.contentHeight - list.height))
                        onActivated: Moonlight.switchTo(modelData.id)
                    }
                }
                Label {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    role: "body"
                    font.pixelSize: Theme.px(22)
                    color: Theme.muted
                    text: "Switching stops " + Life.appLabel + " on the host first."
                }
                Item { width: 1; height: Theme.px(6) }
                OverlayButton {
                    id: otherRow
                    iconName: "hosts"
                    text: "Other hosts"
                    subtitle: root.otherHosts.map(h => h.name).join(" · ") || "Pair another PC"
                    KeyNavigation.up: apps.count > 0 ? apps.itemAt(apps.count - 1) : sheet.backItem
                    onActivated: root.otherHostsRequested()
                }
            }
        }
    }
}
