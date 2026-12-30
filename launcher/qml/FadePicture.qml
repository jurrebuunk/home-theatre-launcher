import QtQuick
import QtQuick.Effects

// A full-screen picture that cross-fades to the next one once that has
// loaded, also between blurred and sharp (a cover blurred, then the artist's
// fanart.tv picture when the lookup returns). The old picture stays until the
// new one is ready, so nothing pops or flashes.
Item {
    id: root
    property string source: ""
    property bool blurred: false
    property int duration: 800
    // A picture is (or is becoming) visible.
    readonly property bool hasPicture: slots.itemAt(0) && slots.itemAt(1)
                                       && (slots.itemAt(0).ready || slots.itemAt(1).ready)

    readonly property bool canBlur: GraphicsInfo.api !== GraphicsInfo.Software
    property int front: 0
    property var urls: ["", ""]
    property var blurs: [false, false]

    function update() {
        if (urls[front] === source && blurs[front] === blurred)
            return
        const next = 1 - front
        const u = urls.slice()
        u[next] = source
        const b = blurs.slice()
        b[next] = blurred
        urls = u
        blurs = b
        front = next
    }
    onSourceChanged: Qt.callLater(update)
    onBlurredChanged: Qt.callLater(update)
    Component.onCompleted: update()

    Repeater {
        id: slots
        model: 2
        Item {
            id: slot
            required property int index
            anchors.fill: parent
            readonly property int blurPx: root.blurs[index] && root.canBlur ? Theme.px(48) : 0
            readonly property bool ready: img.status === Image.Ready && root.urls[index] !== ""
            readonly property bool isFront: index === root.front
            readonly property var other: slots.itemAt(1 - index)
            // The front one once loaded; the back one until the front has loaded.
            opacity: isFront ? (ready ? 1 : 0) : (ready && other && !other.ready && root.urls[root.front] !== "" ? 1 : 0)
            visible: opacity > 0
            z: isFront ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: root.duration; easing.type: Easing.InOutQuad } }
            Image {
                id: img
                anchors.fill: parent
                anchors.margins: -slot.blurPx
                source: root.urls[slot.index]
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize: Qt.size(1920, 1080)
                visible: slot.blurPx === 0
            }
            MultiEffect {
                anchors.fill: img
                visible: slot.blurPx > 0
                source: visible ? img : null
                autoPaddingEnabled: false
                blurEnabled: true
                blur: 1
                blurMax: Math.max(1, slot.blurPx)
            }
        }
    }
}
