import QtQuick

// Home tile (400×225): rounded card with the app icon, the label below it.
// Focused: accent fill and the focus ring (no grow).
// Search uses it smaller (cardWidth / cardHeight); `marked` outlines the
// result that Open starts.
// A suspended app (still running behind home): the whole card darkens, a
// soft light rises from its bottom-left corner behind a pause mark and the
// title — the game, what its player plays (MPRIS), or "Suspended".
Item {
    id: root
    property var app
    property int index
    property real cardWidth: Theme.px(Theme.layout.tile.width)
    property real cardHeight: Theme.px(Theme.layout.tile.height)
    property int labelSize: Theme.px(28)
    property real labelGap: Theme.px(22)
    property bool marked: false
    property bool showLabel: true
    signal activated()
    signal library()
    signal closeRequested()

    readonly property bool blocked: Life.cleanupIncomplete
    readonly property var suspendedEntry: {
        const list = Life.suspended
        for (let i = 0; i < list.length; ++i)
            if (root.app && list[i].id === root.app.id)
                return list[i]
        return null
    }
    readonly property string runningTitle: {
        const e = root.suspendedEntry
        if (!e)
            return ""
        if (e.title !== "")
            return e.title
        const m = (Mpris.revision, Mpris.forApp(e.id))
        return m.title || "Suspended"
    }
    width: cardWidth
    height: showLabel ? card.height + labelGap + label.height : card.height
    z: activeFocus ? 2 : 0

    Item {
        id: card
        width: parent.width
        height: root.cardHeight

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusCard
            color: root.activeFocus ? Theme.accent : Theme.card
        }
        FocusFrame { shown: root.activeFocus }
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusCard
            color: "transparent"
            border.color: Theme.accent
            border.width: Theme.line(3)
            visible: root.marked && !root.activeFocus
        }
        Icon {
            anchors.centerIn: parent
            isApp: true
            appPath: root.app.icon
            size: Math.round(Theme.px(Theme.layout.iconSize) * Math.min(1, root.cardHeight / Theme.px(Theme.layout.tile.height)))
            // Wordmark logos fill a wider box than square icons.
            boxWidth: Math.min(card.width - Theme.px(64), Math.round(size * 1.9))
            tint: root.activeFocus ? Theme.onFocus : root.blocked ? Theme.faint : Theme.accent
        }
        RunningOverlay {
            visible: root.suspendedEntry !== null
            readonly property real scaleBy: Math.min(1, root.cardHeight / Theme.px(Theme.layout.tile.height))
            // Focused, it says what OK does.
            text: root.activeFocus ? "Resume" : root.runningTitle
            textSize: Theme.px(32) * scaleBy
            margin: Theme.px(28) * scaleBy
        }
    }
    Label {
        id: label
        visible: root.showLabel
        anchors.top: card.bottom
        anchors.topMargin: root.labelGap
        x: Theme.px(4)
        width: parent.width - x
        elide: Text.ElideRight
        font.pixelSize: root.labelSize
        font.weight: Font.DemiBold
        text: root.app.label
        color: root.blocked ? Theme.muted : Theme.heading
    }

    Keys.onPressed: (event) => {
        if (Theme.isSelect(event.key)) {
            event.accepted = true
            root.activated()
        } else if (Theme.isAlt(event.key) && (root.app.type === "moonlight" || root.app.type === "library")) {
            event.accepted = true
            root.library()
        } else if (event.key === Qt.Key_Delete && root.suspendedEntry !== null) { // X / Square, not a typed x
            event.accepted = true
            root.closeRequested()
        }
    }
    MouseArea {
        anchors.fill: card
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onPositionChanged: Theme.hoverFocus(root)
        onClicked: { root.forceActiveFocus(); root.activated() }
    }
}
