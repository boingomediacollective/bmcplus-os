import QtQuick
Text {
    id: t
    property bool quiet: false
    textFormat: Text.PlainText   // file, drive and network names come from outside, so they are never read as markup
    color: quiet ? Theme.quiet : Theme.ink
    font.family: Theme.font
    font.pixelSize: 14
    renderType: Text.QtRendering
    lineHeight: wrapMode === Text.NoWrap ? 1 : 1.18
    // The text size from Settings. Each text keeps the size it was drawn with and grows from there.
    property real plain: 0
    property bool made: false
    readonly property real grows: Theme.text
    onGrowsChanged: if (made) fit()
    Component.onCompleted: { made = true; if (grows !== 1) fit() }
    function fit() { if (!plain) plain = font.pixelSize; font.pixelSize = Math.max(8, Math.round(plain * grows)) }
}
