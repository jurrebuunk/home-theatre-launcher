pragma Singleton
import QtQuick

// Flatwork TV tokens from the generated configuration. Sizes are px at
// 1920×1080 multiplied by uiScale; px() maps them to the real output.
//
// The look: the picture is the interface. Artwork fills the screen and
// follows focus; focus lifts (scale) and rings; everything else steps back
// (dimRest). Pills for actions, rounded cards for content, sheets for menus.
QtObject {
    property real screenHeight: 1080
    readonly property real k: (Cfg.layout.uiScale || 1) * screenHeight / 1080
    function px(v) { return Math.round(v * k) }
    function line(v) { return v > 0 ? Math.max(1, px(v)) : 0 }

    readonly property var layout: Cfg.layout

    // Mouse: Main tracks real pointer moves. Hovering focuses things only
    // right after the pointer itself moved (not when content scrolls under a
    // resting pointer); after appearance.cursor.hideAfter idle seconds the
    // cursor hides.
    property double lastPointerMove: 0
    property bool pointerActive: false
    property bool pointerInside: false
    property real pointerX: -1      // scene position
    property real pointerY: -1
    property bool pointerHold: false // edge scrolling: keep the cursor shown
    function pointerMoved() { return pointerActive && Date.now() - lastPointerMove < 250 }
    function hoverFocus(item) {
        if (item && !item.activeFocus && pointerMoved())
            item.forceActiveFocus()
    }

    // Colour
    readonly property color bg: Cfg.colors.bg
    readonly property color sheet: Cfg.colors.sheet
    readonly property color card: Cfg.colors.card
    readonly property color raised: Cfg.colors.raised
    readonly property color lineColor: Cfg.colors.line
    readonly property color heading: Cfg.colors.heading
    readonly property color text: Cfg.colors.text
    readonly property color muted: Cfg.colors.muted
    readonly property color faint: Cfg.colors.faint
    readonly property color accent: Cfg.colors.accent
    readonly property color focusRing: Cfg.colors.focusRing
    readonly property color success: Cfg.colors.success
    readonly property color warning: Cfg.colors.warning
    readonly property color danger: Cfg.colors.danger
    readonly property color scrim: Cfg.colors.scrim
    // A focused row, pill or key is filled with the heading colour, dark text on it.
    readonly property color focusFill: heading
    readonly property color onFocus: bg
    // Pills and back buttons that sit straight on a picture.
    readonly property color onPicture: Qt.rgba(scrim.r, scrim.g, scrim.b, 0.7)

    // Older names, still used by a few views.
    readonly property color background: bg
    readonly property color surface: raised
    readonly property color surfaceAlt: Qt.lighter(raised, 1.18)
    readonly property color border: lineColor
    readonly property color focus: focusRing
    readonly property color error: danger

    // Type
    readonly property string ui: Cfg.fonts.ui
    readonly property string mono: Cfg.fonts.mono
    function font(role) { return px(Cfg.fonts.sizes[role] || 26) }

    // Shape
    readonly property int radiusCard: px(layout.radius.card)
    readonly property int radiusSheet: px(layout.radius.sheet)
    readonly property int radiusKey: px(layout.radius.key)
    readonly property int borderWidth: line(1)

    // Focus
    readonly property real focusScale: layout.focus.scale
    readonly property int focusWidth: line(layout.focus.ring)
    readonly property int focusOffset: px(layout.focus.offset)
    readonly property real dimRest: layout.focus.dimRest

    // Motion (ms)
    readonly property int focusMs: layout.motion.focus
    readonly property int backdropMs: layout.motion.backdrop
    readonly property int sheetMs: layout.motion.sheet
    readonly property int transitionMs: layout.motion.focus

    // Layout
    readonly property int safeX: px(layout.safeMargin)
    readonly property int safeY: px(layout.safeMarginVertical)
    readonly property int sheetWidth: px(layout.sheet.width)
    readonly property int sheetInset: px(layout.sheet.inset)
    readonly property int sheetPadding: px(layout.sheet.padding)

    function isSelect(key) { return Cfg.selectKeys.indexOf(key) >= 0 }
    function isBack(key) { return Cfg.backKeys.indexOf(key) >= 0 }
    // Controller Y / Triangle arrives as F2, X / Square as Delete.
    function isAlt(key) { return key === Qt.Key_F2 }
    function isDelete(key) { return key === Qt.Key_Delete || key === Qt.Key_X }

    function hex(c) { return String(c).substring(1) }
    function icon(name, c) { return "image://icon/" + name + "?c=" + hex(c) }
    function appIcon(path, c) {
        if (!path)
            return icon("device", c)
        if (path.startsWith("builtin:"))
            return "image://icon/builtin/" + path.substring(8) + "?c=" + hex(c)
        return "image://icon/file" + path + "?c=" + hex(c)
    }
    // A picture setting (absolute path, builtin:<name> or a URL) as an image source.
    function picture(p) {
        if (!p)
            return ""
        if (p.startsWith("builtin:"))
            return "image://icon/background/" + p.substring(8)
        if (p.startsWith("/"))
            return "file://" + encodeURI(p)
        return p
    }
    // Status icon for the primary connection: Wi-Fi bars or Ethernet.
    function networkIcon() {
        if (Nm.primaryKind === "wifi")
            return Net.state === "offline" && Net.reason === "nolink" ? "wifi-off"
                 : Nm.wifiBars >= 3 ? "wifi" : Nm.wifiBars === 2 ? "wifi-2" : "wifi-1"
        return Net.state === "offline" && Net.reason === "nolink" ? "ethernet-off" : "ethernet"
    }
    function soundIcon(kind) { return kind === "tv" ? "tv" : kind === "headphones" ? "headphones" : "speaker" }
    function wifiIcon(bars) { return bars >= 3 ? "wifi" : bars === 2 ? "wifi-2" : "wifi-1" }
    function deviceIcon(kind) {
        return ["gamepad", "keyboard", "mouse", "headphones", "speaker", "phone", "remote"].indexOf(kind) >= 0
            ? kind : "bluetooth"
    }
}
