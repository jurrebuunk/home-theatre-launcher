import QtQuick

// A start that failed, or a stop that did not finish: a dialog on the
// app's picture with Retry / Stop again and Dismiss, and the technical
// details folded away. Never a shell.
FocusScope {
    id: root
    property bool shown: false
    readonly property bool stopKind: Life.errorKind === "stop"
    property bool detailsOpen: false
    readonly property var app: Cfg.apps.find(a => a.id === Life.appId) || ({})

    visible: shown
    onShownChanged: {
        detailsOpen = false
        if (shown)
            primary.forceActiveFocus()
    }

    MouseArea { anchors.fill: parent }
    Backdrop {
        anchors.fill: parent
        source: Life.session.art || Theme.picture(root.app.backdrop || "")
        scrim: Theme.layout.scrim.dialog
        playing: false
    }

    Rectangle {
        anchors.centerIn: parent
        width: Theme.px(960)
        height: column.height + 2 * Theme.px(56)
        radius: Theme.radiusSheet
        color: Theme.card
        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
        layer.effect: DropShadow {}

        Column {
            id: column
            anchors.centerIn: parent
            width: parent.width - 2 * Theme.px(56)
            spacing: Theme.px(30)

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.px(120)
                height: width
                radius: width / 2
                color: root.stopKind ? Theme.warning : Theme.danger
                Icon {
                    anchors.centerIn: parent
                    name: root.stopKind ? "warning-triangle" : "x"
                    size: Theme.px(64)
                    tint: Theme.onFocus
                }
            }
            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.px(48)
                font.weight: Font.DemiBold
                font.letterSpacing: -Theme.px(48) * 0.02
                text: Life.errorTitle
            }
            Label {
                visible: root.stopKind || Life.cleanupIncomplete
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                role: "body"
                font.pixelSize: Theme.px(28)
                text: "Other apps stay paused until it has stopped."
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.px(16)
                FlatButton {
                    id: primary
                    text: root.stopKind ? "Stop again" : "Retry"
                    iconName: root.stopKind ? "power" : "refresh"
                    onActivated: root.stopKind ? Life.stopAgain() : Life.retry()
                    KeyNavigation.right: dismiss
                    KeyNavigation.down: details
                }
                FlatButton {
                    id: dismiss
                    text: "Dismiss"
                    onActivated: Life.dismiss()
                    KeyNavigation.left: primary
                    KeyNavigation.down: details
                }
            }
            Item {
                id: details
                anchors.horizontalCenter: parent.horizontalCenter
                activeFocusOnTab: true
                width: detailsRow.implicitWidth + Theme.px(44)
                height: Theme.px(56)
                KeyNavigation.up: primary
                Rectangle { anchors.fill: parent; radius: height / 2; color: details.activeFocus ? Theme.focusFill : "transparent" }
                FocusFrame { cornerRadius: details.height / 2 }
                Row {
                    id: detailsRow
                    anchors.centerIn: parent
                    spacing: Theme.px(10)
                    Icon {
                        name: "chevron-small"
                        size: Theme.px(26)
                        rotation: root.detailsOpen ? 90 : 0
                        tint: details.activeFocus ? Theme.onFocus : Theme.muted
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Label {
                        role: "body"
                        font.pixelSize: Theme.px(22)
                        text: "Details"
                        color: details.activeFocus ? Theme.onFocus : Theme.muted
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                Keys.onPressed: (event) => {
                    if (Theme.isSelect(event.key)) {
                        event.accepted = true
                        root.detailsOpen = !root.detailsOpen
                    }
                }
                MouseArea { anchors.fill: parent; onClicked: root.detailsOpen = !root.detailsOpen }
            }
            Rectangle {
                visible: root.detailsOpen
                width: parent.width
                height: detailsText.implicitHeight + Theme.px(44)
                radius: Theme.px(16)
                color: Theme.raised
                Label {
                    id: detailsText
                    anchors.fill: parent
                    anchors.margins: Theme.px(22)
                    role: "value"
                    color: Theme.text
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                    maximumLineCount: 14
                    lineHeight: 1.3
                    text: "app       " + Life.appId + "\n"
                          + (Life.session.hostName ? "host      " + Life.session.hostName + "\n" : "")
                          + "reason    " + Life.errorDetails
                }
            }
        }
    }

    Keys.onPressed: (event) => {
        if (Theme.isBack(event.key)) {
            event.accepted = true
            Life.dismiss()
        }
    }
}
