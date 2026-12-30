import QtQuick
import BMC.System
import "health.js" as Words
import "hub.js" as Hubs
// One crash report: what happened, and everything it holds when it is opened. Buttons for it go inside.
Column {
    id: c
    property var row
    property string when                // in words
    property string laptop
    property bool open: false
    default property alias content: more.data
    width: parent ? parent.width : 0
    Press {
        width: parent.width; height: texts.implicitHeight + 22; ringInside: true; label: Words.title(c.row) + ", " + sub.text
        Accessible.description: c.open ? "Open" : "Closed"
        onClicked: c.open = !c.open
        Rectangle { visible: c.y > 0; width: parent.width; height: 1; color: Theme.fill2 }
        Column {
            id: texts
            width: parent.width - 34; spacing: 2; anchors.verticalCenter: parent.verticalCenter
            T { text: Words.title(c.row); font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
            T { id: sub; text: (c.row.times > 1 ? c.row.times + " times, last " + Hubs.low(c.when) : c.when.charAt(0).toUpperCase() + c.when.slice(1)) + (c.row.version ? ", bmcOS " + c.row.version : ""); quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight }
        }
        Glyph { name: "next"; size: 14; rotation: c.open ? 270 : 90; color: Theme.quiet; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter } }
    }
    Column {
        visible: c.open; width: parent.width; spacing: 8; bottomPadding: 14
        T { visible: text; text: Words.why(c.row); width: parent.width; wrapMode: Text.WordWrap }
        T { visible: text; text: c.row.trace ?? ""; quiet: true; font.family: "Geist Mono"; font.pixelSize: 12; width: parent.width; wrapMode: Text.WrapAnywhere; maximumLineCount: 20; elide: Text.ElideRight }
        Row { id: more; spacing: 8
            Btn { id: copy; label: "Copy the report"; onClicked: { clip.text = Words.whole(c.row, c.laptop); clip.selectAll(); clip.copy(); clip.text = ""; label = "Copied"; back.restart() }
                Timer { id: back; interval: 2000; onTriggered: copy.label = "Copy the report" } } }
        TextEdit { id: clip; visible: false }
    }
}
