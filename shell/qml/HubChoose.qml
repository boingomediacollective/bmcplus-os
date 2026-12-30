import QtQuick
import QtQuick.Controls.Basic
import BMC.System
// Picks files from this laptop. Folders open with a click; `kinds` are the only files that show.
Rectangle {
    id: c
    property var kinds: []
    property bool several: false
    property var chosen: []
    property var then
    visible: false; anchors.fill: parent; color: Qt.rgba(0, 0, 0, .5); z: 95
    function ask(kinds_, several_, then_) { kinds = kinds_; several = several_; then = then_; chosen = []; visible = true; if (!shelf.path) shelf.go(Desk.home); else shelf.go(shelf.path); where.forceActiveFocus() }
    function done(files) { visible = false; if (files.length) then(files) }
    Keys.onEscapePressed: visible = false
    MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: {} }
    Browser { id: shelf }
    Glass {
        tint: Theme.solid; radius: 16; width: Math.min(620, parent.width - 60); height: Math.min(480, parent.height - 60); anchors.centerIn: parent
        Row {
            id: where
            x: 14; y: 14; spacing: 8; focus: true
            Btn { label: ""; icon: "back"; Accessible.name: "Folder above"; enabled: shelf.canUp; onClicked: shelf.up() }
            T { text: shelf.title; font.pixelSize: 17; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        }
        ListView {
            anchors { fill: parent; topMargin: 58; bottomMargin: 62; leftMargin: 10; rightMargin: 10 }
            clip: true; model: shelf.items.filter(i => i.folder || c.kinds.includes(i.kind)); ScrollBar.vertical: ScrollBar {}
            delegate: Press {
                id: f
                required property var modelData
                readonly property bool on: c.chosen.includes(modelData.path)
                width: ListView.view.width; height: 44; label: modelData.name; radius: 8; ringInside: true; solid: true
                onClicked: modelData.folder ? shelf.go(modelData.path) : c.several ? (c.chosen = on ? c.chosen.filter(p => p !== modelData.path) : c.chosen.concat([modelData.path])) : c.done([modelData.path])
                Rectangle { anchors.fill: parent; radius: 8; color: f.on ? Theme.on : f.hovered ? Theme.fill2 : "transparent" }
                FileFace { x: 8; size: 32; kind: f.modelData.kind; path: f.modelData.path; name: f.modelData.name; anchors.verticalCenter: parent.verticalCenter }
                T { x: 58; width: parent.width - 70; text: f.modelData.name; elide: Text.ElideMiddle; color: f.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
            }
            T { visible: parent.count === 0; quiet: true; anchors.centerIn: parent; text: c.kinds.includes("video") ? "No videos in this folder." : c.kinds.includes("pdf") ? "No PDFs in this folder." : "No pictures in this folder." }
        }
        Row {
            spacing: 8; anchors { right: parent.right; bottom: parent.bottom; margins: 14 }
            Btn { label: "Cancel"; onClicked: c.visible = false }
            Btn { visible: c.several; main: true; enabled: c.chosen.length > 0; label: c.chosen.length > 1 ? "Add " + c.chosen.length : "Add"; onClicked: c.done(c.chosen) }
        }
    }
}
