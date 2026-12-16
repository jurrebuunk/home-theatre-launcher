import QtQuick

// One row of the Hosts page. A paired host expands into its actions while it
// has focus (Wake or Open, Main host, Remove); a host found on the network
// and the "Add by address" row start pairing.
FocusScope {
    id: root
    property string kind: "paired" // paired | found | add
    property var host: ({})
    signal upPressed()
    signal downPressed()
    signal openRequested(string uuid)
    signal pairRequested(string address)
    signal addRequested()

    readonly property bool expanded: kind === "paired" && activeFocus
    readonly property string hostState: host.state || ""
    readonly property bool canWake: hostState === "offline" && !!host.canWake
    readonly property bool canOpen: hostState === "online"
    readonly property bool canMain: !host.main
    property bool confirmRemove: false
    onActiveFocusChanged: if (!activeFocus) confirmRemove = false

    width: parent ? parent.width : 0
    height: Theme.px(96) + (expanded ? actions.height + Theme.px(24) : 0)
    Behavior on height { NumberAnimation { duration: Theme.focusMs; easing.type: Easing.OutCubic } }

    function focusFirst() {
        if (kind !== "paired") {
            forceActiveFocus()
            return
        }
        // The buttons are hidden until the row has focus: decide by state.
        ;(canWake ? wake : canOpen ? open : canMain ? main : removeButton).forceActiveFocus()
    }

    // Found hosts and "Add by address" focus as a whole (heading fill); a
    // paired host opens into its actions on a raised card.
    readonly property bool lit: kind !== "paired" && activeFocus
    readonly property color fg: lit ? Theme.onFocus : kind === "add" ? Theme.muted : Theme.heading
    readonly property string stateText: hostState === "online" ? "online"
                                      : hostState === "waking" ? "waking"
                                      : hostState === "checking" ? "checking"
                                      : kind === "found" ? "not paired"
                                      : host.canWake ? "asleep" : "offline"

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusCard
        color: root.lit ? Theme.focusFill : root.kind === "add" ? "transparent" : Theme.raised
        border.color: root.kind === "add" && !root.lit ? Theme.lineColor : root.expanded ? Theme.muted : "transparent"
        border.width: root.kind === "add" || root.expanded ? Theme.line(2) : 0
    }
    FocusFrame { shown: root.lit }

    Item {
        id: header
        width: parent.width
        height: Theme.px(96)

        Icon {
            id: lead
            anchors.left: parent.left
            anchors.leftMargin: Theme.px(26)
            anchors.verticalCenter: parent.verticalCenter
            name: root.kind === "add" ? "plus" : "monitor"
            size: Theme.px(36)
            tint: root.lit ? Theme.onFocus : root.kind === "add" ? Theme.muted : Theme.accent
        }
        Column {
            anchors.left: lead.right
            anchors.leftMargin: Theme.px(22)
            anchors.right: trailing.left
            anchors.rightMargin: Theme.px(20)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(6)
            Label {
                width: parent.width
                text: root.kind === "add" ? "Add by address" : root.host.name || ""
                color: root.fg
                font.weight: root.lit ? Font.DemiBold : root.kind === "add" ? Font.Normal : Font.Medium
            }
            Label {
                visible: root.kind !== "add"
                width: parent.width
                role: "value"
                font.pixelSize: Theme.px(19)
                font.letterSpacing: Theme.px(19) * 0.06
                font.capitalization: Font.AllUppercase
                text: (root.host.address ? root.host.address + " · " : "") + root.stateText
                color: root.lit ? Theme.onFocus
                     : root.hostState === "online" ? Theme.muted
                     : root.hostState === "waking" ? Theme.accent : Theme.muted
            }
        }
        Row {
            id: trailing
            anchors.right: parent.right
            anchors.rightMargin: Theme.px(26)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(20)
            Label {
                visible: root.kind === "paired" && !!root.host.main
                anchors.verticalCenter: parent.verticalCenter
                role: "value"
                font.pixelSize: Theme.px(19)
                text: "MAIN"
                color: Theme.accent
            }
            Icon {
                id: stateIcon
                visible: root.kind === "paired" && root.hostState === "waking"
                anchors.verticalCenter: parent.verticalCenter
                name: "moon"
                size: Theme.px(30)
                tint: Theme.accent
                SequentialAnimation on opacity {
                    running: root.hostState === "waking"
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) stateIcon.opacity = 1
                    NumberAnimation { to: 0.3; duration: 700 }
                    NumberAnimation { to: 1; duration: 700 }
                }
            }
            Icon {
                visible: root.kind === "found"
                anchors.verticalCenter: parent.verticalCenter
                name: "plus"
                size: Theme.px(30)
                tint: root.lit ? Theme.onFocus : Theme.muted
            }
        }
    }

    Row {
        id: actions
        visible: root.expanded
        anchors.top: header.bottom
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(84)
        spacing: Theme.px(12)

        FlatButton {
            id: wake
            visible: root.canWake
            compact: true
            rest: Theme.lineColor
            text: "Wake"
            iconName: "power"
            onActivated: Moonlight.wake(root.host.uuid)
            KeyNavigation.right: root.canMain ? main : removeButton
        }
        FlatButton {
            id: open
            visible: root.canOpen
            compact: true
            rest: Theme.lineColor
            text: "Open"
            iconName: "play"
            onActivated: root.openRequested(root.host.uuid)
            KeyNavigation.right: root.canMain ? main : removeButton
        }
        FlatButton {
            id: main
            visible: root.canMain
            compact: true
            rest: Theme.lineColor
            text: "Make main"
            iconName: "star"
            onActivated: Moonlight.setMain(root.host.uuid)
            KeyNavigation.left: root.canWake ? wake : root.canOpen ? open : null
            KeyNavigation.right: removeButton
        }
        FlatButton {
            id: removeButton
            compact: true
            rest: Theme.lineColor
            text: root.confirmRemove ? "Remove " + (root.host.name || "") + "?" : "Remove"
            iconName: "trash"
            danger: true
            onActivated: {
                if (!root.confirmRemove) {
                    root.confirmRemove = true
                    return
                }
                Moonlight.remove(root.host.uuid)
            }
            KeyNavigation.left: root.canMain ? main : root.canWake ? wake : root.canOpen ? open : null
        }
    }

    // Losing the focused button (e.g. Wake once the host is up) keeps focus in the row.
    onHostStateChanged: if (expanded && !(wake.activeFocus || open.activeFocus || main.activeFocus || removeButton.activeFocus))
                            Qt.callLater(focusFirst)

    Keys.onUpPressed: root.upPressed()
    Keys.onDownPressed: root.downPressed()
    Keys.onPressed: (event) => {
        if (!Theme.isSelect(event.key) || root.kind === "paired")
            return
        event.accepted = true
        if (root.kind === "found")
            root.pairRequested(root.host.address)
        else
            root.addRequested()
    }
    MouseArea {
        anchors.fill: header
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        // Paired hosts open into actions: click only, or the list would jump.
        onPositionChanged: if (root.kind !== "paired" && !root.activeFocus && Theme.pointerMoved()) root.focusFirst()
        onClicked: {
            root.focusFirst()
            if (root.kind === "found") root.pairRequested(root.host.address)
            else if (root.kind === "add") root.addRequested()
        }
    }
}
