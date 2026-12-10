import QtQuick

// A game's logo (transparent PNG from Steam or SteamGridDB): fits a box of
// at most maxWidth × maxHeight, left-aligned, keeping its own shape.
Image {
    property real maxWidth: Theme.px(760)
    property real maxHeight: Theme.px(280)
    readonly property real ratio: implicitHeight > 0 ? implicitWidth / implicitHeight : 0
    width: ratio > 0 ? Math.min(maxWidth, maxHeight * ratio) : 0
    height: ratio > 0 ? width / ratio : 0
    visible: source != "" && status === Image.Ready
    fillMode: Image.PreserveAspectFit
    sourceSize.width: maxWidth
    asynchronous: true
    smooth: true
    mipmap: true
}
