import QtQuick
import BMC.System
// Labelled picture: the one it has, or a new one dropped in or chosen. `file` is the new one, `gone` means take it away.
Column {
    id: p
    property string label
    property string info
    property string url
    property string file
    property bool gone: false
    property bool whole: false         // a logo: shown whole, on dark
    property real shape: 16 / 9
    property var chooser
    readonly property string shown: file ? Desk.fileUrl(file) : gone ? "" : url
    readonly property bool touched: file !== "" || (gone && url !== "")
    width: parent ? parent.width : 300; spacing: 6
    T { text: p.label; visible: text; font.pixelSize: 13; font.weight: Font.Medium }
    Row {
        spacing: 12
        Rectangle {
            width: p.shape < 1 ? 78 : 150; height: Math.round(width / p.shape); radius: 8; color: p.whole ? "#0b1322" : Theme.fill; border.color: Theme.ring; clip: true
            Glyph { name: "picture"; color: Theme.quiet; anchors.centerIn: parent; visible: im.status !== Image.Ready }
            Image { id: im; anchors { fill: parent; margins: 1 } source: p.shown; asynchronous: true; autoTransform: true; fillMode: p.whole ? Image.PreserveAspectFit : Image.PreserveAspectCrop; sourceSize.width: 320 }
            Spot { radius: 8; act: files => { const f = Files.locals(files).find(x => Files.kindAt(x) === "picture"); if (f) { p.file = f; p.gone = false } } }
        }
        Column {
            spacing: 6; anchors.verticalCenter: parent.verticalCenter
            Btn { label: p.shown ? "Change" : "Choose a picture"; onClicked: p.chooser.ask(["picture"], false, f => { p.file = f[0]; p.gone = false }) }
            Btn { visible: p.shown !== ""; label: "Remove"; onClicked: { p.file = ""; p.gone = true } }
            T { visible: text; text: p.info; quiet: true; font.pixelSize: 13; width: 210; wrapMode: Text.WordWrap }
        }
    }
}
