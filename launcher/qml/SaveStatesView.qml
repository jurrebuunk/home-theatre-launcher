import QtQuick

// Save states sheet (emulators): pick Save or Load, then a slot. Saving
// over a slot replaces it; loading asks first.
FocusScope {
    id: root
    property string mode: "save" // save | load
    property int confirmSlot: 0  // load waiting for a second press
    signal closeRequested()
    function focusDefault() { (slots.itemAt(0) || modes.itemAt(0)).forceActiveFocus() }
    function when(ms) {
        if (!ms)
            return ""
        const d = new Date(ms), now = new Date()
        const days = Math.floor((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 86400000)
        if (days === 0) return Qt.formatTime(d, "HH:mm")
        if (days === 1) return "Yesterday"
        if (days < 7) return Qt.formatDate(d, "ddd") + " " + Qt.formatTime(d, "HH:mm")
        return Qt.formatDate(d, "d MMM")
    }
    function pick(slot) {
        if (mode === "save") {
            Saves.save(slot)
        } else if (Saves.times[slot - 1] > 0) {
            if (confirmSlot === slot)
                Saves.load(slot)
            else
                confirmSlot = slot
        }
    }
    onModeChanged: confirmSlot = 0

    Sheet {
        id: sheet
        focus: true
        title: "Save states"
        onBackRequested: root.confirmSlot ? root.confirmSlot = 0 : root.closeRequested()
        hints: [{ a: "select", t: root.mode === "save" ? "Save" : "Load" }, { a: "back", t: "Back" }]
        actions: Segmented {
            id: modes
            options: [{ value: "save", text: "Save", icon: "save" }, { value: "load", text: "Load", icon: "history" }]
            current: root.mode
            onChosen: (v) => root.mode = v
            Keys.onDownPressed: root.focusDefault()
        }

        Column {
            width: parent.width
            spacing: Theme.px(12)
            Repeater {
                id: slots
                model: Saves.slotCount
                OverlayButton {
                    id: row
                    required property int index
                    readonly property int slot: index + 1
                    readonly property real time: Saves.times[index] || 0
                    rowHeight: Theme.px(84)
                    iconName: time > 0 ? "save" : ""
                    dashed: time === 0
                    text: root.confirmSlot === slot ? "Load slot " + slot + "? Press again" : "Slot " + slot
                    value: root.when(time).toUpperCase()
                    enabled: root.mode === "save" || time > 0
                    opacity: enabled ? 1 : 0.5
                    KeyNavigation.up: index > 0 ? slots.itemAt(index - 1) : modes.itemAt(0)
                    KeyNavigation.down: index < slots.count - 1 ? slots.itemAt(index + 1) : null
                    onActiveFocusChanged: if (!activeFocus && root.confirmSlot === slot) root.confirmSlot = 0
                    onActivated: root.pick(slot)
                }
            }
            Label {
                topPadding: Theme.px(6)
                role: "body"
                font.pixelSize: Theme.px(22)
                color: Theme.muted
                text: "Saving over a slot replaces it. Loading asks first."
            }
        }
    }
}
