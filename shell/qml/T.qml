import QtQuick
Text {
    property bool quiet: false
    textFormat: Text.PlainText   // file, drive and network names come from outside, so they are never read as markup
    color: quiet ? Theme.quiet : Theme.ink
    font.family: "Geist"
    font.pixelSize: 14
    renderType: Text.QtRendering
    lineHeight: wrapMode === Text.NoWrap ? 1 : 1.18
}
