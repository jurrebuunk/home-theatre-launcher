import QtQuick

// Text entry sheet with an on-screen keyboard for controllers and remotes:
// A types the highlighted key, X deletes, Menu submits, B cancels. A
// physical keyboard types directly.
FocusScope {
    id: root
    readonly property bool textEntry: true // physical letters stay letters (KeyAliases)
    property string title
    property string iconName: "lock"
    property bool secret: false
    property string text
    property string submitText: "Connect"
    property string mode: "lower"        // lower, upper, symbols, symbols2
    property int maxLength: 64
    property string error
    property string hint
    // Host names / IP addresses: '.' and ':' instead of '-' and '_'.
    property bool address: false
    signal submitted(string text)
    signal cancelled()
    // Left on the first key of a row (search: to the results).
    signal leftEdge()

    property bool reveal: false
    property int row: 2
    property int col: 7
    property bool onEye: false

    function focusDefault() { cursor.forceActiveFocus() }

    readonly property real gap: Theme.px(10)
    // Ten keys fill the sheet's width.
    readonly property real unit: Math.floor((Math.min(Theme.sheetWidth, width - 2 * Theme.sheetInset)
                                             - 2 * Theme.sheetPadding - 9 * gap) / 10)
    function keyWidth(w) { return w * unit + (w - 1) * gap }

    function chars(s, w) { return s.split("").map(c => ({ k: "char", t: c, w: w || 1 })) }
    readonly property var rows: {
        const sym = mode === "symbols" || mode === "symbols2"
        const upper = mode === "upper"
        const r = []
        r.push(chars("1234567890"))
        if (sym) {
            r.push(chars("!@#$%^&*()"))
            r.push(chars("-_=+[]{}<>"))
            r.push([{ k: "shift", t: mode === "symbols2" ? "1/2" : "2/2", w: 1.5 }]
                   .concat(chars(mode === "symbols2" ? "\"\\|~`€£" : ".,?/:;'"))
                   .concat([{ k: "bksp", w: 1.5 }]))
        } else {
            const l = s => upper ? s.toUpperCase() : s
            r.push(chars(l("qwertyuiop")))
            r.push(chars(l("asdfghjkl") + (address ? (upper ? ":" : ".") : (upper ? "_" : "-"))))
            r.push([{ k: "shift", w: 1.5 }].concat(chars(l("zxcvbnm"))).concat([{ k: "bksp", w: 1.5 }]))
        }
        r.push([{ k: "mode", t: sym ? "abc" : "#+=", w: 2 }, { k: "space", w: 5 }, { k: "submit", t: submitText, w: 3 }])
        return r
    }

    function keyX(r, c) {
        let x = 0
        for (let i = 0; i < c; ++i)
            x += keyWidth(rows[r][i].w) + gap
        return x
    }
    function moveVertical(d) {
        if (onEye) {
            if (d > 0) { onEye = false; row = 0; col = rows[0].length - 1 }
            return
        }
        const target = row + d
        if (target < 0) {
            if (secret) onEye = true
            return
        }
        if (target >= rows.length)
            return
        const center = keyX(row, col) + keyWidth(rows[row][col].w) / 2
        let best = 0, bestDist = 1e9
        for (let i = 0; i < rows[target].length; ++i) {
            const c = keyX(target, i) + keyWidth(rows[target][i].w) / 2
            if (Math.abs(c - center) < bestDist) { bestDist = Math.abs(c - center); best = i }
        }
        row = target
        col = best
    }
    function moveHorizontal(d) {
        if (onEye)
            return
        if (d < 0 && col === 0) {
            leftEdge()
            return
        }
        col = Math.max(0, Math.min(rows[row].length - 1, col + d))
    }
    function insert(s) {
        if (text.length + s.length > maxLength)
            return
        text += s
        error = ""
        if (mode === "upper")
            mode = "lower" // shift is one-shot
    }
    function backspace() { text = text.substring(0, text.length - 1); error = "" }
    function press(key) {
        switch (key.k) {
        case "char": insert(key.t); break
        case "space": insert(" "); break
        case "bksp": backspace(); break
        case "shift":
            mode = mode === "lower" ? "upper" : mode === "upper" ? "lower" : mode === "symbols" ? "symbols2" : "symbols"
            break
        case "mode": mode = (mode === "symbols" || mode === "symbols2") ? "lower" : "symbols"; break
        case "submit": root.submitted(text); break
        }
    }
    onRowsChanged: col = Math.min(col, rows[row].length - 1)

    property color backdrop: "transparent" // unused, kept for callers
    MouseArea { anchors.fill: parent }

    Sheet {
        id: sheet
        focus: true
        title: root.title
        backButton: true
        hints: [{ a: "select", t: "Type" }, { a: "delete", t: "Delete" }, { a: "menu", t: root.submitText },
                { a: "back", t: "Cancel" }]
        onBackRequested: root.cancelled()

        Item {
            id: cursor
            focus: true
            Keys.onPressed: (event) => {
                const k = event.key
                const ctrl = event.modifiers & Qt.ControlModifier
                event.accepted = true
                if (k === Qt.Key_Up) root.moveVertical(-1)
                else if (k === Qt.Key_Down) root.moveVertical(1)
                else if (k === Qt.Key_Left) root.moveHorizontal(-1)
                else if (k === Qt.Key_Right) root.moveHorizontal(1)
                else if (k === Qt.Key_Backspace || k === Qt.Key_Delete) root.backspace()
                else if (k === Qt.Key_Menu || (ctrl && (k === Qt.Key_Return || k === Qt.Key_Enter))) root.submitted(root.text)
                else if (k === Qt.Key_Escape || k === Qt.Key_Back) root.cancelled()
                else if (event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127)
                    root.insert(event.text)
                else if (Theme.isSelect(k)) {
                    if (root.onEye) root.reveal = !root.reveal
                    else root.press(root.rows[root.row][root.col])
                } else if (Theme.isBack(k)) root.cancelled()
                else event.accepted = false
            }
        }


        Column {
            width: parent.width
            spacing: Theme.px(22)

            Row {
                spacing: root.gap
                Rectangle {
                    width: root.keyWidth(10) - (root.secret ? Theme.px(80) + root.gap : 0)
                    height: Theme.px(80)
                    radius: Theme.radiusCard
                    color: Theme.raised
                    border.color: Theme.muted
                    border.width: Theme.line(2)
                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.px(26)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(2)
                        Icon { name: root.iconName; size: Theme.px(28); tint: Theme.accent; anchors.verticalCenter: parent.verticalCenter }
                        Item { width: Theme.px(14); height: 1 }
                        Label {
                            id: field
                            anchors.verticalCenter: parent.verticalCenter
                            role: "value"
                            font.pixelSize: Theme.px(30)
                            font.letterSpacing: root.secret && !root.reveal ? Theme.px(6) : 0
                            text: root.secret && !root.reveal ? "•".repeat(root.text.length) : root.text
                            width: Math.min(implicitWidth, root.keyWidth(10) - Theme.px(220))
                            elide: Text.ElideLeft
                        }
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.line(3)
                            height: Theme.px(38)
                            radius: width / 2
                            color: Theme.heading
                            SequentialAnimation on opacity {
                                running: root.visible
                                loops: Animation.Infinite
                                NumberAnimation { to: 1; duration: 0 }
                                PauseAnimation { duration: 530 }
                                NumberAnimation { to: 0; duration: 0 }
                                PauseAnimation { duration: 530 }
                            }
                        }
                    }
                }
                KeyButton {
                    visible: root.secret
                    width: Theme.px(80)
                    height: Theme.px(80)
                    radius: width / 2
                    iconName: root.reveal ? "eye-off" : "eye"
                    highlighted: root.onEye && cursor.activeFocus
                    onClicked: root.reveal = !root.reveal
                }
            }
            Label {
                visible: root.error !== "" || root.hint !== ""
                width: parent.width
                wrapMode: Text.WordWrap
                role: "body"
                font.pixelSize: Theme.px(22)
                color: root.error !== "" ? Theme.danger : Theme.muted
                text: root.error || root.hint
            }

            Column {
                spacing: root.gap
                Repeater {
                    model: root.rows
                    Row {
                        id: keyRow
                        readonly property int rowIndex: index
                        spacing: root.gap
                        Repeater {
                            model: modelData
                            KeyButton {
                                width: root.keyWidth(modelData.w)
                                height: Theme.px(76)
                                text: modelData.k === "submit" ? root.submitText : (modelData.t || "")
                                iconName: modelData.k === "shift" && !modelData.t ? "shift"
                                        : modelData.k === "bksp" ? "backspace"
                                        : modelData.k === "space" ? "space" : ""
                                primary: modelData.k === "submit"
                                highlighted: !root.onEye && cursor.activeFocus && root.row === keyRow.rowIndex && root.col === index
                                border.color: Theme.accent
                                border.width: modelData.k === "shift" && root.mode === "upper" && !highlighted ? Theme.line(2) : 0
                                onClicked: { root.row = keyRow.rowIndex; root.col = index; root.onEye = false; root.press(modelData) }
                                onHovered: { root.row = keyRow.rowIndex; root.col = index; root.onEye = false; cursor.forceActiveFocus() }
                            }
                        }
                    }
                }
            }
        }
    }
}
