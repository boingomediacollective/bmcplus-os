import QtQuick
import BMC.System
import "help.js" as Help
// Help and tips. Everything here works without the internet.
FocusScope {
    id: a
    property string group: "start"
    property var topic: null
    readonly property string title: "Help"
    readonly property var shown: find.text.trim() ? Help.find(find.text) : Help.all.filter(t => t.group === group)
    focus: true
    Component.onCompleted: find.forceActiveFocus()
    Keys.onEscapePressed: topic = null

    SidePane {
        id: side; width: 252
        SearchBox { id: find; width: parent.width; hint: "What do you need?"; onTextChanged: a.topic = null }
        Column { y: 46; width: parent.width; spacing: 2
            Repeater { model: Help.groups; SideTab { required property var modelData; label: modelData[1]; icon: modelData[2]; on: !find.text.trim() && a.group === modelData[0]; onClicked: { find.text = ""; a.group = modelData[0]; a.topic = null } } } }
    }
    Flickable {
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom } clip: true; contentHeight: col.implicitHeight + 50; boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            x: 28; y: 22; width: parent.width - 56; spacing: 8
            Btn { visible: a.topic !== null; label: "Back"; icon: "back"; onClicked: a.topic = null }
            T { text: a.topic ? a.topic.title : find.text.trim() ? "Answers" : Help.groups.find(g => g[0] === a.group)[1]; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; width: parent.width; wrapMode: Text.WordWrap; topPadding: a.topic ? 8 : 0; bottomPadding: 6 }
            Repeater {
                model: a.topic || (a.group === "keys" && !find.text.trim()) ? [] : a.shown
                Press { id: r; required property var modelData; width: col.width; height: 48; radius: 10; label: modelData.title; onClicked: a.topic = modelData
                    Rectangle { anchors.fill: parent; radius: 10; color: r.hovered ? Theme.fill2 : Theme.fill }
                    T { text: r.label; x: 16; width: parent.width - 50; elide: Text.ElideRight; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                    Glyph { name: "next"; size: 14; color: Theme.quiet; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } } }
            }
            T { visible: find.text.trim() !== "" && !a.topic && a.shown.length === 0; text: "Nothing about that yet. Try other words."; quiet: true }
            Repeater {
                model: !a.topic && a.group === "keys" && !find.text.trim() ? Help.keys : []
                Item { required property var modelData; width: col.width; height: 38
                    T { text: parent.modelData[1]; anchors.verticalCenter: parent.verticalCenter }
                    Rectangle { width: kt.implicitWidth + 20; height: 26; radius: 6; color: Theme.fill2; anchors { right: parent.right; verticalCenter: parent.verticalCenter } T { id: kt; text: parent.parent.modelData[0]; font.pixelSize: 13; font.weight: Font.Medium; anchors.centerIn: parent } }
                    Rectangle { width: parent.width; height: 1; color: Theme.fill2; anchors.bottom: parent.bottom } }
            }
            Repeater {
                model: a.topic ? a.topic.body.split("\n") : []
                Item { id: ln; required property string modelData; required property int index
                    readonly property bool step: modelData.startsWith("- ")
                    readonly property int n: a.topic ? a.topic.body.split("\n").slice(0, index + 1).filter(l => l.startsWith("- ")).length : 0
                    width: col.width; height: lt.implicitHeight + 8
                    Rectangle { visible: ln.step; width: 24; height: 24; radius: 12; color: Theme.fill2; T { text: ln.n; font.pixelSize: 13; font.weight: Font.DemiBold; anchors.centerIn: parent } }
                    T { id: lt; text: ln.step ? ln.modelData.slice(2) : ln.modelData; x: ln.step ? 36 : 0; y: ln.step ? 2 : 0; width: Math.min(560, parent.width - x); wrapMode: Text.WordWrap; font.pixelSize: 15 } }
            }
            Btn { visible: !!a.topic?.open && !!Shell.app(a.topic.open); main: true; big: true; label: "Open " + (Shell.app(a.topic?.open ?? "")?.name ?? ""); onClicked: Shell.open(a.topic.open, a.topic.page) }
        }
    }
}
