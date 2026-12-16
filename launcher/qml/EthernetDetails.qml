import QtQuick

// Link speed, reachability, Automatic/Manual and the IPv4 settings of one
// interface. Manual values are edited with the on-screen keyboard.
FocusScope {
    id: root
    property var details: ({})
    signal leftPressed()
    signal editRequested(string field, string title, string value)

    property bool editing: false
    property string draftAddress
    property string draftGateway
    property string draftDns
    property string error

    readonly property bool editable: !!details.editable
    readonly property string onlineText: details.name === Net.interfaceName
        ? (Net.state === "online" ? "online" : Net.state === "checking" ? "checking"
           : Net.reason === "nolink" ? "no cable" : "offline")
        : (!details.carrier ? "no cable" : details.state === "connected" ? "connected" : "not connected")

    function focusDefault() {
        if (editable)
            (methods.itemAt(editing || details.method === "manual" ? 1 : 0) || methods.itemAt(0)).forceActiveFocus()
        else
            root.forceActiveFocus()
    }
    function setDraft(field, value) {
        if (field === "address") draftAddress = value
        else if (field === "gateway") draftGateway = value
        else draftDns = value
    }
    function choose(method) {
        error = ""
        if (method === "manual") {
            draftAddress = details.address || ""
            draftGateway = details.gateway || ""
            draftDns = details.dns || ""
            editing = true
            Qt.callLater(() => addressField.forceActiveFocus())
        } else {
            editing = false
            if (details.method !== "auto")
                error = Nm.setIpv4(details.name, "auto", "", "", "")
        }
    }
    function apply() {
        error = Nm.setIpv4(details.name, "manual", draftAddress, draftGateway, draftDns)
        if (error === "") {
            editing = false
            Qt.callLater(focusDefault)
        }
    }
    onDetailsChanged: if (!editing) error = ""

    Keys.onLeftPressed: root.leftPressed()

    component Field: Item {
        id: field
        property string label
        property string value
        property string key
        property bool editableField: false
        signal activated()
        activeFocusOnTab: editableField
        width: parent ? parent.width : 0
        height: Theme.px(editableField ? 80 : 56)
        Rectangle {
            visible: field.editableField
            anchors.fill: parent
            radius: Theme.radiusCard
            color: field.activeFocus ? Theme.focusFill : Theme.raised
        }
        FocusFrame { shown: field.activeFocus }
        Label {
            x: field.editableField ? Theme.px(26) : 0
            anchors.verticalCenter: parent.verticalCenter
            role: "body"
            font.pixelSize: Theme.px(24)
            color: field.activeFocus ? Theme.onFocus : Theme.muted
            text: field.label
        }
        Label {
            x: Theme.px(210)
            width: parent.width - x - Theme.px(26)
            anchors.verticalCenter: parent.verticalCenter
            role: "value"
            font.pixelSize: Theme.px(26)
            text: field.value || "—"
            color: field.activeFocus ? Theme.onFocus : field.value ? Theme.heading : Theme.faint
        }
        Keys.onPressed: (event) => {
            if (field.editableField && Theme.isSelect(event.key)) {
                event.accepted = true
                field.activated()
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: field.editableField
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onPositionChanged: Theme.hoverFocus(field)
            onClicked: { field.forceActiveFocus(); field.activated() }
        }
    }
    component Fact: Column {
        property string label
        property string value
        property color tone: Theme.heading
        spacing: Theme.px(6)
        Label { role: "value"; font.pixelSize: Theme.px(18); font.letterSpacing: Theme.px(18) * 0.1; color: Theme.muted; text: parent.label }
        Label { role: "value"; font.pixelSize: Theme.px(24); color: parent.tone; text: parent.value || "—" }
    }

    Column {
        width: parent.width
        spacing: Theme.px(24)

        Row {
            spacing: Theme.px(56)
            Fact { visible: !!root.details.speed; label: "LINK"; value: root.details.speed || "" }
            Fact {
                label: "INTERNET"; value: root.onlineText
                tone: root.onlineText === "online" || root.onlineText === "connected" ? Theme.heading : Theme.warning
            }
            Fact { visible: !!root.details.mac; label: "MAC"; value: root.details.mac || "" }
        }
        Label { role: "body"; font.pixelSize: Theme.px(22); color: Theme.muted; text: "Address" }

        Segmented {
            id: methods
            visible: root.editable
            mono: true
            options: [{ value: "auto", text: "Automatic" }, { value: "manual", text: "Manual" }]
            current: root.editing ? "manual" : (root.details.method || "auto")
            onChosen: (value) => root.choose(value)
            Keys.onDownPressed: root.editing ? addressField.forceActiveFocus() : null
            Keys.onLeftPressed: (event) => {
                if (methods.itemAt(0).activeFocus) root.leftPressed()
                else event.accepted = false
            }
        }
        Label {
            visible: !root.editable
            role: "body"
            color: Theme.faint
            text: Nm.managed ? "This connection is managed outside the launcher"
                             : "Addresses are configured by the system"
        }

        Column {
            width: parent.width
            spacing: Theme.px(10)
            Field {
                id: addressField
                label: "Address"; key: "address"
                value: root.editing ? root.draftAddress : (root.details.address || "")
                editableField: root.editing
                onActivated: root.editRequested("address", "Address", root.draftAddress)
                KeyNavigation.up: methods.itemAt(1)
                KeyNavigation.down: gatewayField
            }
            Field {
                id: gatewayField
                label: "Gateway"; key: "gateway"
                value: root.editing ? root.draftGateway : (root.details.gateway || "")
                editableField: root.editing
                onActivated: root.editRequested("gateway", "Gateway", root.draftGateway)
                KeyNavigation.up: addressField
                KeyNavigation.down: dnsField
            }
            Field {
                id: dnsField
                label: "DNS"; key: "dns"
                value: root.editing ? root.draftDns : (root.details.dns || "")
                editableField: root.editing
                onActivated: root.editRequested("dns", "DNS", root.draftDns)
                KeyNavigation.up: gatewayField
                KeyNavigation.down: applyButton
            }
        }

        Row {
            visible: root.editing
            spacing: Theme.px(16)
            FlatButton {
                id: applyButton
                text: "Apply"; iconName: "check"
                onActivated: root.apply()
                KeyNavigation.up: dnsField
                KeyNavigation.right: cancelButton
            }
            FlatButton {
                id: cancelButton
                text: "Cancel"
                onActivated: { root.editing = false; root.error = ""; Qt.callLater(root.focusDefault) }
                KeyNavigation.up: dnsField
                KeyNavigation.left: applyButton
            }
        }

        Label {
            visible: root.error !== "" || Nm.lastError !== ""
            role: "body"
            color: Theme.danger
            text: root.error || Nm.lastError
        }
    }
}
