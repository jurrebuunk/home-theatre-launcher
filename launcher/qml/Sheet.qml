import QtQuick

// A menu sheet: rounded panel on the right (inset 32, radius 28, padding 44)
// over the picture or the running app. Header: round back button, title and
// optional header actions; the page content below; button prompts at the
// bottom. Back (button or key) emits `back`.
FocusScope {
    id: root
    property string title
    property bool backButton: true
    property var hints: [{ a: "select", t: "Select" }, { a: "back", t: "Back" }]
    property real sheetWidth: Theme.sheetWidth
    property alias backItem: back
    default property alias content: body.data
    property alias actions: actionRow.data
    readonly property alias body: body
    signal backRequested()

    anchors.fill: parent

    // Opening: the sheet grows out of the right edge and fades in (motion.sheet).
    // popOut() plays it backwards, for callers that close it themselves.
    property real shown: 0
    function popIn() {
        outAnim.stop()
        shown = 0
        inAnim.restart()
    }
    function popOut(done) {
        inAnim.stop()
        outAnim.done = done || null
        outAnim.restart()
    }
    onVisibleChanged: if (visible) popIn()
    Component.onCompleted: if (visible) popIn()
    NumberAnimation {
        id: inAnim
        target: root; property: "shown"; to: 1
        duration: Theme.sheetMs; easing.type: Easing.OutCubic
    }
    NumberAnimation {
        id: outAnim
        property var done: null
        target: root; property: "shown"; to: 0
        duration: Math.round(Theme.sheetMs * 0.7); easing.type: Easing.InCubic
        onFinished: if (done) { const d = done; done = null; d() }
    }

    // Clicks outside the sheet do nothing (the page behind stays put).
    MouseArea { anchors.fill: parent }

    Rectangle {
        id: panel
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.margins: Theme.sheetInset
        width: Math.min(root.sheetWidth, root.width - 2 * Theme.sheetInset)
        radius: Theme.radiusSheet
        color: Theme.sheet
        opacity: root.shown
        // Floats over the picture or the app: a soft shadow (GPU renderer only).
        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
        layer.effect: DropShadow {}
        transform: Scale {
            origin.x: panel.width
            origin.y: panel.height / 2
            xScale: 0.94 + 0.06 * root.shown
            yScale: 0.94 + 0.06 * root.shown
        }
        MouseArea { anchors.fill: parent }

        Item {
            id: header
            visible: root.title !== ""
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.sheetPadding
            height: visible ? Theme.px(60) : 0
            RoundButton {
                id: back
                visible: root.backButton
                label: "Back"
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                KeyNavigation.right: actionRow.children.length > 0 ? actionRow.children[0] : null
                onActivated: root.backRequested()
            }
            Label {
                anchors.left: back.visible ? back.right : parent.left
                anchors.leftMargin: back.visible ? Theme.px(18) : 0
                anchors.right: actionRow.left
                anchors.rightMargin: Theme.px(18)
                anchors.verticalCenter: parent.verticalCenter
                role: "title"
                text: root.title
            }
            Row {
                id: actionRow
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(12)
            }
        }

        Item {
            id: body
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: header.bottom
            anchors.bottom: hintBar.top
            anchors.leftMargin: Theme.sheetPadding
            anchors.rightMargin: Theme.sheetPadding
            anchors.topMargin: header.visible ? Theme.px(28) : Theme.sheetPadding
            anchors.bottomMargin: Theme.px(24)
        }

        HintBar {
            id: hintBar
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: Theme.sheetPadding
            anchors.bottomMargin: Theme.sheetPadding
            hints: root.hints
        }
    }

    Keys.onPressed: (event) => {
        if (Theme.isBack(event.key)) {
            event.accepted = true
            root.backRequested()
        }
    }
}
