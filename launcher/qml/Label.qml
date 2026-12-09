import QtQuick

// Text in one of the type roles (sizes from appearance.fonts.sizes):
//   hero     big title on the picture (Geist 700, tight)
//   display  screen / dialog headings
//   title    sheet titles
//   item     list rows and buttons (the default)
//   body     supporting sentences
//   meta     small facts above titles, mono, spaced capitals
//   clock, value, code, idleClock   mono
//   idleDate
// "supporting" is the older name for body.
Text {
    property string role: "item"
    readonly property bool monospace: role === "clock" || role === "value" || role === "code"
                                      || role === "idleClock" || role === "meta"
    readonly property string sizeRole: role === "supporting" ? "body" : role

    font.family: monospace ? Theme.mono : Theme.ui
    // Letter spacing follows the role's size (a font.pixelSize override
    // keeps it; reading font.pixelSize here would be a binding loop).
    readonly property real roleSize: Theme.font(sizeRole)
    font.pixelSize: roleSize
    font.weight: role === "hero" || role === "display" ? Font.Bold
               : role === "title" ? Font.DemiBold
               : role === "item" || role === "clock" || role === "idleClock" ? Font.Medium
               : Font.Normal
    font.letterSpacing: role === "hero" ? -0.035 * roleSize
                      : role === "display" ? -0.03 * roleSize
                      : role === "title" ? -0.02 * roleSize
                      : role === "idleClock" ? -0.04 * roleSize
                      : role === "meta" ? 0.12 * roleSize : 0
    font.capitalization: role === "meta" ? Font.AllUppercase : Font.MixedCase
    lineHeight: role === "hero" ? 0.95 : 1.0
    color: role === "body" || role === "supporting" || role === "meta" ? Theme.text : Theme.heading
    textFormat: Text.PlainText
    elide: Text.ElideRight
}
