import QtQuick

// Bluetooth sheet: power and search (Pair) in the header, paired and nearby
// devices as cards, the pairing prompt and "no adapter" in the same sheet.
// Back closes (and stops searching).
FocusScope {
    id: root
    property bool forceNoAdapter: false
    property bool compact: true // always a sheet now; kept for callers
    signal closeRequested()

    readonly property bool noAdapter: forceNoAdapter || !Bt.serviceAvailable || !Bt.hasAdapter
    readonly property bool pairingOpen: !noAdapter && (Object.keys(Bt.pairing).length > 0 || Object.keys(Bt.request).length > 0)
    property string forgetPath
    property string forgetName
    readonly property int rowCount: Bt.paired.count + Bt.nearby.count

    function focusDefault() {
        if (noAdapter)
            noAdapterView.focusDefault()
        else if (pairingOpen)
            pairing.focusDefault()
        else if (rowCount > 0)
            focusRow(0)
        else
            focusHeader()
    }
    function focusHeader() { scanTool.forceActiveFocus() }
    function rowItem(i) {
        return i < Bt.paired.count ? pairedRows.itemAt(i) : nearbyRows.itemAt(i - Bt.paired.count)
    }
    function focusRow(i) {
        if (rowCount === 0)
            return
        i = Math.max(0, Math.min(rowCount - 1, i))
        const item = rowItem(i)
        if (!item)
            return
        item.focusFirst()
        Qt.callLater(ensureVisible, item)
    }
    function ensureVisible(item) {
        if (Theme.pointerMoved())
            return // the mouse moved focus: the list stays put
        if (!item || list.height <= 0)
            return
        const y = item.mapToItem(listColumn, 0, 0).y
        let target = list.contentY
        if (y - Theme.px(48) < target)
            target = y - Theme.px(48) // keep the section label in view
        else if (y + item.height > target + list.height)
            target = y + item.height - list.height
        list.contentY = Math.max(0, Math.min(target, list.contentHeight - list.height))
    }
    function close() {
        Bt.close()
        closeRequested()
    }

    onNoAdapterChanged: if (activeFocus || visible) Qt.callLater(focusDefault)
    onPairingOpenChanged: if (pairingOpen) pairing.focusDefault(); else Qt.callLater(focusDefault)

    Sheet {
        id: sheet
        visible: !root.noAdapter && !root.pairingOpen && root.forgetPath === ""
        focus: visible
        title: "Bluetooth"
        onBackRequested: root.close()
        actions: [
            FlatButton {
                id: scanTool
                compact: true
                iconName: "bluetooth"
                text: Bt.discovering || Bt.scanRemaining > 0
                      ? "Searching " + Math.floor(Bt.scanRemaining / 60) + ":" + String(Bt.scanRemaining % 60).padStart(2, "0")
                      : "Pair"
                enabled: Bt.powered
                KeyNavigation.left: sheet.backItem
                KeyNavigation.right: powerTool
                Keys.onDownPressed: root.focusRow(0)
                onActivated: Bt.toggleScan()
            },
            Item {
                id: powerTool
                activeFocusOnTab: true
                width: Theme.px(108)
                height: Theme.px(60)
                Accessible.name: "Bluetooth power"
                KeyNavigation.left: scanTool
                Keys.onDownPressed: root.focusRow(0)
                Rectangle { anchors.fill: parent; radius: height / 2; color: powerTool.activeFocus ? Theme.focusFill : Theme.raised }
                FocusFrame { cornerRadius: powerTool.height / 2 }
                Toggle { anchors.centerIn: parent; checked: Bt.powered; inverted: powerTool.activeFocus }
                Keys.onPressed: (event) => {
                    if (Theme.isSelect(event.key)) { event.accepted = true; Bt.setPowered(!Bt.powered) }
                }
                MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onPositionChanged: Theme.hoverFocus(powerTool); onClicked: { powerTool.forceActiveFocus(); Bt.setPowered(!Bt.powered) } }
            }
        ]

        // Remaining search time
        Rectangle {
            visible: Bt.discovering || Bt.scanRemaining > 0
            anchors.right: parent.right
            y: -Theme.px(16)
            width: Theme.px(120) * Math.max(0, Bt.scanRemaining) / Math.max(1, Bt.scanDuration)
            height: Theme.px(4)
            radius: height / 2
            color: Theme.accent
        }

        Flickable {
            FastWheel {}
            id: list
            anchors.fill: parent
            clip: true
            contentHeight: listColumn.height
            boundsBehavior: Flickable.StopAtBounds
            Behavior on contentY { enabled: !list.moving; NumberAnimation { duration: Theme.focusMs } }

            Column {
                id: listColumn
                width: list.width
                spacing: Theme.px(12)

                Label { role: "body"; font.pixelSize: Theme.px(22); color: Theme.muted; text: "Paired" }
                Label {
                    visible: Bt.paired.count === 0
                    role: "body"; color: Theme.faint
                    text: "No paired devices"
                }
                Repeater {
                    id: pairedRows
                    model: Bt.paired
                    DeviceRow {
                        path: model.path; name: model.name; kind: model.kind
                        connected: model.connected; trusted: model.trusted; paired: true; busy: model.busy
                        battery: model.battery
                        onUpPressed: index === 0 ? root.focusHeader() : root.focusRow(index - 1)
                        onDownPressed: root.focusRow(index + 1)
                        onForgetRequested: (p, n) => { root.forgetPath = p; root.forgetName = n; forgetCancel.forceActiveFocus() }
                    }
                }
                Item { width: 1; height: Theme.px(12) }
                Label { role: "body"; font.pixelSize: Theme.px(22); color: Theme.muted; text: "Nearby" }
                Label {
                    visible: Bt.nearby.count === 0
                    role: "body"; color: Theme.faint
                    text: !Bt.powered ? "Bluetooth is off" : Bt.discovering ? "Searching…" : "Choose Pair to find devices"
                }
                Repeater {
                    id: nearbyRows
                    model: Bt.nearby
                    DeviceRow {
                        path: model.path; name: model.name; kind: model.kind
                        connected: false; trusted: false; paired: false; busy: model.busy
                        battery: model.battery
                        onUpPressed: Bt.paired.count + index === 0 ? root.focusHeader()
                                   : root.focusRow(Bt.paired.count + index - 1)
                        onDownPressed: root.focusRow(Bt.paired.count + index + 1)
                    }
                }
            }
        }
    }

    // Forget confirmation
    Sheet {
        visible: root.forgetPath !== ""
        focus: visible
        title: "Forget " + root.forgetName + "?"
        onBackRequested: { root.forgetPath = ""; Qt.callLater(root.focusDefault) }
        Column {
            width: parent.width
            spacing: Theme.px(28)
            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                role: "body"
                font.pixelSize: Theme.px(28)
                text: "It will need to be paired again."
            }
            Row {
                spacing: Theme.px(16)
                FlatButton {
                    id: forgetConfirm
                    text: "Forget"; iconName: "trash"; danger: true
                    KeyNavigation.right: forgetCancel
                    onActivated: { Bt.forget(root.forgetPath); root.forgetPath = ""; Qt.callLater(root.focusDefault) }
                }
                FlatButton {
                    id: forgetCancel
                    text: "Cancel"
                    KeyNavigation.left: forgetConfirm
                    onActivated: { root.forgetPath = ""; Qt.callLater(root.focusDefault) }
                }
            }
        }
    }

    PairingDialog {
        id: pairing
        anchors.fill: parent
        visible: root.pairingOpen
        focus: visible
    }

    NoAdapterView {
        id: noAdapterView
        anchors.fill: parent
        visible: root.noAdapter
        focus: visible
        unavailable: !Bt.serviceAvailable
        onCloseRequested: root.close()
    }

    Keys.onPressed: (event) => {
        if (!Theme.isBack(event.key))
            return
        event.accepted = true
        if (root.pairingOpen)
            Bt.cancelPairing()
        else if (root.forgetPath !== "") {
            root.forgetPath = ""
            Qt.callLater(root.focusDefault)
        } else
            root.close()
    }
}
