import QtQuick
import BMC.System
// Workspaces and saved layouts, on Windows key and W.
Glass {
    id: s
    tint: Theme.panel; radius: 18
    width: Math.min(parent.width - 40, Math.max(700, Pref.spaces * 196 + 100)); height: Math.min(parent.height - 80, c.implicitHeight + 44)
    property int renaming: -1
    function show() { renaming = -1; Spaces.look(); forceActiveFocus() }
    MouseArea { anchors.fill: parent }
    Timer { id: soon; interval: 250; onTriggered: Spaces.look() }
    Flickable {
        anchors { fill: parent; margins: 22 } contentHeight: c.implicitHeight; clip: true; boundsBehavior: Flickable.StopAtBounds
        Column {
            id: c
            width: parent.width; spacing: 12
            T { text: "Workspaces"; font.pixelSize: 20; font.weight: Font.DemiBold; Accessible.role: Accessible.Heading; Accessible.name: text }
            Flow {
                id: maps
                width: parent.width; spacing: 12
                Repeater {
                    id: each
                    model: Pref.spaces
                    Column {
                        id: one
                        required property int index
                        spacing: 6
                        SpaceMap {
                            width: 184; height: 104; label: "Workspace " + (one.index + 1) + ", " + windows.length + (windows.length === 1 ? " window" : " windows"); here: Spaces.now === one.index
                            windows: Layouts.windows.filter(w => w.space === one.index || (w.space < 0))
                            onClicked: { Spaces.go(one.index); Shell.pane = "" }
                            onDropped: (id, at) => {
                                for (let i = 0; i < each.count; i++) { const it = each.itemAt(i), p = it.mapFromItem(null, at.x, at.y); if (i !== one.index && it.contains(p)) Spaces.put([{ id: id, space: i }]) }
                                soon.restart()
                            }
                        }
                        T { text: "" + (one.index + 1); quiet: Spaces.now !== one.index; font.weight: Font.Medium; anchors.horizontalCenter: parent.horizontalCenter }
                    }
                }
                Press {
                    visible: Pref.spaces < 9; width: 44; height: 104; radius: 9; label: "Add a workspace"; onClicked: { Pref.spaces = Pref.spaces + 1; soon.restart() }
                    Rectangle { anchors.fill: parent; radius: 9; color: parent.hovered ? Theme.fill2 : Theme.fill }
                    Glyph { name: "plus"; anchors.centerIn: parent }
                }
            }
            T { quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap; text: Pref.spaces > 1 ? "Drag a window to another workspace. The last one can be removed in Settings, and its windows move over." : "Add a workspace to keep, say, editing and planning apart." }
            Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
            T { text: "Saved layouts"; font.pixelSize: 20; font.weight: Font.DemiBold; Accessible.role: Accessible.Heading; Accessible.name: text }
            T { visible: Layouts.saved.length === 0; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "Open your apps the way you like them, then save it here. Opening a layout brings every window back to its place." }
            Repeater {
                model: Layouts.saved
                Item {
                    id: row
                    required property var modelData
                    required property int index
                    width: c.width; height: 74
                    Row {
                        id: pics
                        spacing: 6; anchors.verticalCenter: parent.verticalCenter
                        Repeater { model: Math.min(2, row.modelData.spaces); SpaceMap { required property int index; still: true; activeFocusOnTab: false; width: 104; height: 60; windows: row.modelData.windows.filter(w => w.space === index || w.space < 0) } }
                    }
                    Column {
                        anchors { left: pics.right; leftMargin: 16; right: tools.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        T { visible: s.renaming !== row.index; text: row.modelData.name; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
                        Field { visible: s.renaming === row.index; label: "New name"; width: parent.width; height: 34; big: 14; onVisibleChanged: if (visible) { text = row.modelData.name; forceActiveFocus() } onAccepted: { Layouts.rename(row.index, text); s.renaming = -1 } }
                        T { visible: s.renaming !== row.index; quiet: true; font.pixelSize: 13; text: row.modelData.windows.length + (row.modelData.windows.length === 1 ? " window" : " windows") }
                    }
                    Row {
                        id: tools
                        spacing: 6; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        Btn { label: "Open"; main: true; onClicked: { Shell.pane = ""; Layouts.open(row.index) } }
                        Btn { label: "Rename"; onClicked: s.renaming = s.renaming === row.index ? -1 : row.index }
                        Btn { label: "Remove"; onClicked: Layouts.remove(row.index) }
                    }
                }
            }
            Row {
                spacing: 8
                Field { id: name; label: "Name for this layout"; hint: "Name, such as Editing"; width: 260; height: 38; big: 14; onAccepted: go.clicked() }
                Btn { id: go; label: "Save what’s open now"; height: 38; onClicked: { Layouts.save(name.text); name.text = "" } }
            }
        }
    }
}
