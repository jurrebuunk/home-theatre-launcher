import QtQuick

// Starting / Closing: the app's (or game's) picture, its name big at the
// bottom left, a running bar and — while closing — each part as it stops.
// No percentages, no artificial delays. B cancels a start.
FocusScope {
    id: root
    property bool shown: false
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.focusMs } }
    readonly property bool closing: Life.state === "closing"
    readonly property var app: Cfg.apps.find(a => a.id === Life.appId) || ({})
    onShownChanged: if (shown && Life.state === "launching") forceActiveFocus()

    // Swallow input while visible (Home is handled globally).
    MouseArea { anchors.fill: parent }

    Backdrop {
        anchors.fill: parent
        source: Life.session.art || Theme.picture(root.app.backdrop || "")
        scrim: 0.6
        playing: false
    }

    Column {
        anchors.left: parent.left
        anchors.leftMargin: Theme.safeX
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.px(140)
        width: parent.width - 2 * Theme.safeX
        spacing: Theme.px(26)
        Label {
            role: "meta"
            text: (root.app.label || "") + (Life.session.hostName ? " · " + Life.session.hostName : "")
        }
        Label {
            role: "hero"
            width: parent.width
            text: Life.appLabel
        }
        Row {
            topPadding: Theme.px(10)
            spacing: Theme.px(28)
            IndeterminateBar {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(480)
                running: root.visible
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                font.pixelSize: Theme.px(30)
                text: root.closing ? "Closing…" : "Starting…"
            }
        }
        Row {
            visible: root.closing && Life.steps.length > 1
            spacing: Theme.px(28)
            Repeater {
                model: Life.steps
                Label {
                    role: "value"
                    font.pixelSize: Theme.px(20)
                    color: modelData.state === "stopped" ? Theme.muted : Theme.text
                    text: (modelData.label + " · " + modelData.state).toUpperCase()
                }
            }
        }
    }
    HintBar {
        visible: !root.closing
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: Theme.safeX
        anchors.bottomMargin: Theme.safeY
        hints: [{ a: "back", t: "Cancel" }]
    }
    Keys.onPressed: (event) => {
        if (Theme.isBack(event.key) && Life.state === "launching") {
            event.accepted = true
            Life.home()
        }
    }
}
