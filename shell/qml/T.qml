import QtQuick
Text {
    property bool quiet: false
    color: quiet ? Theme.quiet : Theme.ink
    font.family: "Geist"
    font.pixelSize: 14
    renderType: Text.QtRendering
    lineHeight: wrapMode === Text.NoWrap ? 1 : 1.18
}
