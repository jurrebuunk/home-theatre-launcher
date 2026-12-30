import QtQuick

// The mouse wheel on a list or page: about three times the usual distance
// per notch, with a short glide. On a sideways-only list (or with Shift) the
// wheel scrolls sideways. Put it inside the Flickable / ListView / GridView.
WheelHandler {
    id: h
    // Declared inside a Flickable a handler lands on its contentItem: walk up.
    property Item flick: {
        let p = parent
        while (p && p.flickableDirection === undefined)
            p = p.parent
        return p
    }
    property real factor: 3
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    target: null

    property real goalX: 0
    property real goalY: 0
    function clamp(v, lo, hi) { return Math.max(lo, Math.min(v, hi)) }
    onWheel: (event) => {
        const f = flick
        if (!f)
            return
        const touch = event.pixelDelta.x !== 0 || event.pixelDelta.y !== 0
        let dx = touch ? event.pixelDelta.x * 1.5 : event.angleDelta.x * factor
        let dy = touch ? event.pixelDelta.y * 1.5 : event.angleDelta.y * factor
        const sidewaysOnly = f.contentHeight <= f.height + 1 && f.contentWidth > f.width + 1
        if ((event.modifiers & Qt.ShiftModifier) || (sidewaysOnly && dx === 0)) {
            dx = dy
            dy = 0
        }
        if (dy !== 0) {
            const minY = f.originY - f.topMargin
            const maxY = Math.max(minY, f.originY + f.contentHeight + f.bottomMargin - f.height)
            goalY = clamp((animY.running ? goalY : f.contentY) - dy, minY, maxY)
            animY.to = goalY
            animY.restart()
        }
        if (dx !== 0) {
            const minX = f.originX - f.leftMargin
            const maxX = Math.max(minX, f.originX + f.contentWidth + f.rightMargin - f.width)
            goalX = clamp((animX.running ? goalX : f.contentX) - dx, minX, maxX)
            animX.to = goalX
            animX.restart()
        }
    }
    property NumberAnimation animY: NumberAnimation { target: h.flick; property: "contentY"; duration: 220; easing.type: Easing.OutCubic }
    property NumberAnimation animX: NumberAnimation { target: h.flick; property: "contentX"; duration: 220; easing.type: Easing.OutCubic }
}
