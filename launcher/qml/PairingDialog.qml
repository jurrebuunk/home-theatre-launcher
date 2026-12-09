import QtQuick

// Pairing / agent prompt: passkey confirmation, code display, PIN entry,
// authorisation. Trust is only granted through the explicit checkbox.
FocusScope {
    id: root
    readonly property var req: Bt.request
    readonly property var pair: Bt.pairing
    readonly property string type: req.type || ""
    readonly property string stage: pair.stage || ""
    readonly property string deviceName: req.name || pair.name || ""
    readonly property string kind: req.kind || pair.kind || "device"

    readonly property bool showsCode: type === "confirm" || type === "displayPasskey" || type === "displayPin"
    readonly property bool asksCode: type === "requestPin" || type === "requestPasskey"
    readonly property bool asksAuth: type === "authorize" || type === "authorizeService"
    readonly property bool isError: stage === "error" && type === ""
    readonly property bool working: type === "" && stage === "working"
    property int remaining: Bt.pairingTimeout

    function focusDefault() {
        if (isError || working || type === "displayPasskey" || type === "displayPin")
            cancelButton.forceActiveFocus()
        else if (type === "confirm" && trustRow.visible)
            okButton.forceActiveFocus()
        else if (asksCode)
            digits.forceActiveFocus()
        else
            okButton.forceActiveFocus()
    }
    function formatted(code) {
        return code.length === 6 ? code.substring(0, 3) + " " + code.substring(3) : code
    }

    onTypeChanged: {
        remaining = Bt.pairingTimeout
        if (visible)
            Qt.callLater(focusDefault)
    }
    onStageChanged: if (visible) Qt.callLater(focusDefault)

    Timer {
        interval: 1000
        repeat: true
        running: root.visible && root.type !== ""
        onTriggered: {
            root.remaining -= 1
            if (root.remaining <= 0)
                Bt.rejectRequest()
        }
    }

    property color backdrop: "transparent" // unused, kept for callers

    Sheet {
        title: "Pair device"
        focus: true
        hints: [{ a: "select", t: "Select" }, { a: "back", t: "Cancel" }]
        onBackRequested: {
            if (root.asksAuth && root.stage === "")
                Bt.rejectRequest()
            else
                Bt.cancelPairing()
        }

    Column {
        width: parent.width
        spacing: Theme.px(28)

        Row {
            spacing: Theme.px(18)
            Icon { name: Theme.deviceIcon(root.kind); size: Theme.px(48); tint: Theme.accent; anchors.verticalCenter: parent.verticalCenter }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                font.pixelSize: Theme.px(40)
                font.weight: Font.DemiBold
                text: root.deviceName
            }
        }

        // Code shown for confirmation / typing on the device
        Rectangle {
            visible: root.showsCode
            width: parent.width
            height: Theme.px(190)
            radius: Theme.px(24)
            color: Theme.raised
            Label {
                anchors.centerIn: parent
                role: "code"
                font.pixelSize: Theme.px(104)
                font.letterSpacing: Theme.px(104) * 0.08
                text: root.formatted(root.req.code || "")
            }
        }
        Label {
            visible: root.showsCode || root.asksAuth || root.working
            width: parent.width
            wrapMode: Text.WordWrap
            role: "body"; color: Theme.muted
            text: root.type === "displayPasskey" || root.type === "displayPin" ? "Type this code on the device"
                : root.type === "confirm" ? "Check that the same number shows on the device"
                : root.asksAuth ? "Allow " + root.deviceName + " to connect?"
                : "Pairing…"
        }
        IndeterminateBar { visible: root.working; width: parent.width; running: visible }

        // PIN / passkey entry
        DigitEntry {
            id: digits
            visible: root.asksCode
            length: root.type === "requestPasskey" ? 6 : 4
            KeyNavigation.down: trustRow.visible ? trustRow : okButton
        }

        Label {
            visible: root.isError
            width: parent.width
            wrapMode: Text.WordWrap
            role: "body"; color: Theme.danger
            text: root.pair.message || ""
        }

        OverlayButton {
            id: trustRow
            visible: !root.asksAuth && !root.isError && root.stage !== ""
            property bool checked: false
            iconName: "shield-check"
            text: "Trust this device"
            subtitle: "Reconnects without asking"
            KeyNavigation.up: root.asksCode ? digits : null
            KeyNavigation.down: okButton.visible ? okButton : cancelButton
            onActivated: { checked = !checked; Bt.setTrustOnPair(checked) }
            Toggle { checked: trustRow.checked; inverted: trustRow.activeFocus; anchors.verticalCenter: parent.verticalCenter }
            Connections {
                target: Bt
                function onPairingChanged() { if (Object.keys(Bt.pairing).length === 0) trustRow.checked = false }
            }
        }

        Row {
            spacing: Theme.px(16)
            FlatButton {
                id: okButton
                visible: root.type === "confirm" || root.asksCode || root.asksAuth
                text: root.asksAuth ? "Allow" : "Pair"
                iconName: "check"
                KeyNavigation.right: cancelButton
                KeyNavigation.up: trustRow.visible ? trustRow : root.asksCode ? digits : null
                onActivated: Bt.acceptRequest(root.asksCode ? digits.value : "")
            }
            FlatButton {
                id: cancelButton
                text: root.isError ? "Close" : root.asksAuth ? "Deny" : "Cancel"
                KeyNavigation.left: okButton.visible ? okButton : null
                KeyNavigation.up: trustRow.visible ? trustRow : null
                onActivated: {
                    if (root.asksAuth && root.stage === "")
                        Bt.rejectRequest()
                    else
                        Bt.cancelPairing()
                }
            }
            Label {
                visible: root.type !== ""
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: Theme.px(12)
                role: "value"
                font.pixelSize: Theme.px(24)
                color: Theme.muted
                text: Math.floor(root.remaining / 60) + ":" + String(root.remaining % 60).padStart(2, "0")
            }
        }
    }
    }
}
