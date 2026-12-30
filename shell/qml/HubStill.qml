import QtQuick
// A picture from the site, cut to fit, with a plain tile until it is there.
Rectangle {
    id: s
    property string source
    property string glyph: "film"
    radius: 5; color: Theme.fill2; clip: true
    Glyph { name: s.glyph; size: Math.min(24, parent.height * .5); color: Theme.quiet; anchors.centerIn: parent; visible: im.status !== Image.Ready }
    Image { id: im; anchors.fill: parent; source: s.source; asynchronous: true; fillMode: Image.PreserveAspectCrop; sourceSize.width: Math.min(960, Math.max(160, s.width * 2)) }
}
