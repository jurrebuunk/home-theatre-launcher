import QtQuick

// A game's logo (transparent PNG from Steam or SteamGridDB) beside its title:
// as tall as the title, as wide as the logo's own shape allows.
Image {
    property real maxWidth: Theme.px(440)
    height: Theme.px(124)
    width: implicitHeight > 0 ? Math.min(maxWidth, Math.round(height * implicitWidth / implicitHeight)) : 0
    visible: source != "" && status === Image.Ready
    fillMode: Image.PreserveAspectFit
    sourceSize.height: height * 2
    asynchronous: true
    smooth: true
    mipmap: true
}
