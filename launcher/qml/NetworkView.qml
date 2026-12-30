import QtQuick

// Network sheet: interface tabs (Ethernet / Wi-Fi); for Wi-Fi the power
// switch, a timed search and the visible networks, for Ethernet the link
// details and the address settings.
FocusScope {
    id: root
    property string debugView
    property bool compact: true // always a sheet now; kept for callers
    readonly property bool entryOpen: !!entry
    signal closeRequested()

    readonly property var details: Nm.details
    readonly property bool wifi: details.kind === "wifi"
    // Text entry: { purpose: "password" | "hidden-ssid" | "hidden-password" | "ip", ... }
    property var entry: null
    property string hiddenSsid

    function focusDefault() {
        if (debugView === "network-wifi")
            focusRow(2) // matches the design mock-up
        else if (entry)
            entryView.focusDefault()
        else if (wifi && Nm.networks.count > 0 && Nm.wifiEnabled)
            focusRow(0)
        else if (!wifi && details.editable)
            ethernet.focusDefault()
        else
            focusInterface()
    }
    function focusInterface() {
        const i = Nm.interfaces.findIndex(x => x.name === Nm.selected)
        const tab = tabs.itemAt(Math.max(0, i))
        if (tab)
            tab.forceActiveFocus()
    }
    readonly property int rowCount: Nm.networks.count + (Nm.wifiEnabled && Nm.managed ? 1 : 0)
    function focusRow(i) {
        if (rowCount === 0)
            return
        i = Math.max(0, Math.min(rowCount - 1, i))
        const item = i < Nm.networks.count ? wifiRows.itemAt(i) : hiddenRow
        if (!item)
            return
        if (item === hiddenRow) hiddenRow.forceActiveFocus()
        else item.focusFirst()
        Qt.callLater(ensureVisible, item)
    }
    function ensureVisible(item) {
        if (Theme.pointerMoved())
            return // the mouse moved focus: the list stays put
        if (!item || list.height <= 0)
            return
        const y = item.mapToItem(listColumn, 0, 0).y
        let target = list.contentY
        if (y < target)
            target = y
        else if (y + item.height > target + list.height)
            target = y + item.height - list.height
        list.contentY = Math.max(0, Math.min(target, list.contentHeight - list.height))
    }
    function enterContent() {
        if (wifi) focusRow(0)
        else if (details.editable) ethernet.focusDefault()
    }
    function openHidden() {
        openEntry({ purpose: "hidden-ssid", title: "Hidden network", icon: "wifi", secret: false, text: "", submit: "Next" })
    }
    function close() {
        Nm.close()
        closeRequested()
    }

    // Connect flow: a password only when the network needs one.
    function requestConnect(ssid) {
        if (Nm.needsPassword(ssid))
            openEntry({ purpose: "password", title: ssid, icon: "lock", secret: true, text: "", submit: "Connect", ssid: ssid })
        else
            Nm.connectNetwork(ssid, "", false)
    }
    function openEntry(e) {
        entry = e
        Qt.callLater(() => entryView.focusDefault())
    }
    function closeEntry() {
        entry = null
        Qt.callLater(focusDefault)
    }
    function submitEntry(text) {
        const e = entry
        if (e.purpose === "hidden-ssid") {
            if (text.trim() === "") { entryView.error = "Enter a network name"; return }
            hiddenSsid = text
            openEntry({ purpose: "hidden-password", title: text, icon: "lock", secret: true, text: "",
                        submit: "Connect", hint: "Leave empty for an open network" })
            return
        }
        if (e.purpose === "ip") {
            ethernet.setDraft(e.field, text.trim())
            entry = null
            Qt.callLater(() => ethernet.forceActiveFocus())
            return
        }
        const ssid = e.purpose === "hidden-password" ? hiddenSsid : e.ssid
        const err = Nm.connectNetwork(ssid, text, e.purpose === "hidden-password")
        if (err !== "") {
            entryView.error = err
            return
        }
        closeEntry()
    }

    Component.onCompleted: {
        Nm.open()
        if (debugView === "network-password")
            openEntry({ purpose: "password", title: "Neighbours", icon: "lock", secret: true, text: "hunter22", submit: "Connect", ssid: "Neighbours" })
    }
    Connections {
        target: Nm
        function onConnectingChanged() {
            if (Nm.connecting.stage === "error" && Nm.connecting.message === "Wrong password" && !root.entry)
                root.openEntry({ purpose: "password", title: Nm.connecting.ssid, icon: "lock", secret: true, text: "",
                                 submit: "Connect", ssid: Nm.connecting.ssid, error: "Wrong password" })
        }
    }

    MouseArea { anchors.fill: parent }

    Sheet {
        id: page
        visible: !root.entry
        focus: visible
        title: "Network"
        onBackRequested: root.close()
        actions: [
            FlatButton {
                id: scanTool
                visible: root.wifi && Nm.managed
                compact: true
                iconName: "refresh"
                enabled: Nm.wifiEnabled
                text: Nm.scanning ? "Searching " + Math.floor(Nm.scanRemaining / 60) + ":" + String(Nm.scanRemaining % 60).padStart(2, "0")
                                  : "Search"
                KeyNavigation.left: page.backItem
                KeyNavigation.right: powerTool
                Keys.onDownPressed: root.focusInterface()
                onActivated: Nm.toggleScan()
            },
            Item {
                id: powerTool
                visible: root.wifi && Nm.managed
                activeFocusOnTab: true
                width: Theme.px(108)
                height: Theme.px(60)
                Accessible.name: "Wi-Fi power"
                KeyNavigation.left: scanTool
                Keys.onDownPressed: root.focusInterface()
                Rectangle { anchors.fill: parent; radius: height / 2; color: powerTool.activeFocus ? Theme.focusFill : Theme.raised }
                FocusFrame { cornerRadius: powerTool.height / 2 }
                Toggle { anchors.centerIn: parent; checked: Nm.wifiEnabled; inverted: powerTool.activeFocus }
                Keys.onPressed: (event) => {
                    if (Theme.isSelect(event.key)) { event.accepted = true; Nm.setWifiEnabled(!Nm.wifiEnabled) }
                }
                MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onPositionChanged: Theme.hoverFocus(powerTool); onClicked: { powerTool.forceActiveFocus(); Nm.setWifiEnabled(!Nm.wifiEnabled) } }
            }
        ]

        Segmented {
            id: tabs
            anchors.top: parent.top
            anchors.left: parent.left
            followFocus: true
            options: Nm.interfaces.map(i => ({ value: i.name, text: i.label, icon: i.kind === "wifi" ? "wifi" : "ethernet" }))
            current: Nm.selected
            onChosen: (value) => Nm.select(value)
            Keys.onDownPressed: root.enterContent()
            Keys.onUpPressed: (scanTool.visible ? scanTool : page.backItem).forceActiveFocus()
        }

        // Ethernet (or any interface without a network list)
        EthernetDetails {
            id: ethernet
            visible: !root.wifi && Nm.interfaces.length > 0
            anchors.top: tabs.bottom
            anchors.topMargin: Theme.px(28)
            anchors.left: parent.left
            anchors.right: parent.right
            details: root.details
            onLeftPressed: root.focusInterface()
            onEditRequested: (field, title, value) => root.openEntry({ purpose: "ip", field: field, title: title, icon: "ethernet",
                                                                      secret: false, text: value, submit: "Done", mode: "symbols" })
        }
        Label {
            visible: Nm.interfaces.length === 0
            anchors.centerIn: parent
            role: "body"
            color: Theme.muted
            text: "No network interfaces"
        }

        // Wi-Fi networks
        Flickable {
            FastWheel {}
            id: list
            visible: root.wifi
            anchors.top: tabs.bottom
            anchors.topMargin: Theme.px(28)
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            clip: true
            contentHeight: listColumn.height
            boundsBehavior: Flickable.StopAtBounds
            Behavior on contentY { enabled: !list.moving; NumberAnimation { duration: Theme.focusMs } }

            Column {
                id: listColumn
                width: list.width
                spacing: Theme.px(12)
                Label {
                    visible: !Nm.managed || !Nm.wifiEnabled || Nm.networks.count === 0
                    width: parent.width
                    wrapMode: Text.WordWrap
                    role: "body"; color: Theme.faint
                    text: !Nm.managed ? "Wi-Fi is not managed by the launcher (enable behavior.network.networkmanager)"
                        : !Nm.wifiEnabled ? "Wi-Fi is off"
                        : Nm.scanning ? "Searching…" : "No networks found"
                }
                Repeater {
                    id: wifiRows
                    model: Nm.networks
                    NetworkRow {
                        ssid: model.ssid; bars: model.bars; secured: model.secured
                        active: model.active; saved: model.saved
                        onUpPressed: index === 0 ? root.focusInterface() : root.focusRow(index - 1)
                        onDownPressed: root.focusRow(index + 1)
                        onConnectRequested: (s) => root.requestConnect(s)
                    }
                }
                OverlayButton {
                    id: hiddenRow
                    visible: Nm.wifiEnabled && Nm.managed
                    dashed: true
                    iconName: "plus"
                    text: "Hidden network"
                    Keys.onUpPressed: Nm.networks.count > 0 ? root.focusRow(Nm.networks.count - 1) : root.focusInterface()
                    onActivated: root.openHidden()
                }
            }
        }
    }

    TextEntry {
        id: entryView
        anchors.fill: parent
        visible: !!root.entry
        backdrop: "transparent" // the view's own background covers the app
        enabled: visible
        title: root.entry ? root.entry.title : ""
        iconName: root.entry ? root.entry.icon : "lock"
        secret: root.entry ? root.entry.secret : false
        submitText: root.entry ? root.entry.submit : "Connect"
        maxLength: root.entry && root.entry.purpose === "hidden-ssid" ? 32 : 63
        onSubmitted: (text) => root.submitEntry(text)
        onCancelled: root.closeEntry()
        Connections {
            target: root
            function onEntryChanged() {
                if (!root.entry)
                    return
                entryView.text = root.entry.text || ""
                entryView.error = root.entry.error || ""
                entryView.hint = root.entry.hint || ""
                entryView.mode = root.entry.mode || "lower"
                entryView.reveal = false
                entryView.onEye = false
                entryView.row = 2
                entryView.col = 7
            }
        }
    }

    Keys.onPressed: (event) => {
        if (!Theme.isBack(event.key))
            return
        event.accepted = true
        if (root.entry)
            root.closeEntry()
        else
            root.close()
    }
}
