import QtQuick

// Recoloured line icon (name from assets/icons) or app icon (appPath).
Image {
    property string name
    property string appPath
    property bool isApp: false
    property color tint: Theme.heading
    property int size: Theme.px(32)
    // Wider box for logos (app icons on home tiles); 0 = square.
    property int boxWidth: 0

    width: boxWidth > 0 ? boxWidth : size
    height: size
    sourceSize: Qt.size(width, height)
    fillMode: Image.PreserveAspectFit
    smooth: true
    source: isApp ? Theme.appIcon(appPath, tint) : (name ? Theme.icon(name, tint) : "")
}
