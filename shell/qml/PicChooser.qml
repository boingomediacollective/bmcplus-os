import QtQuick
import QtQuick.Controls.Basic
import BMC.System
// Choose files inside Settings: folders and pictures as they look, or any other kind by its name.
Rectangle {
    id: p
    property bool shown: false
    property bool many: false
    property var kinds: ["picture"]
    property var ends: []                 // only names that end like this, such as [".conf"]
    property string title: "Choose a picture"
    property string yes: "Add"
    property var chosen: []
    signal picked(var paths)
    anchors.fill: parent; visible: shown; color: Qt.rgba(0, 0, 0, .55); z: 95
    function open(from) { chosen = []; b.go(from || Desk.home + "/Pictures"); shown = true; grid.forceActiveFocus() }
    function done() { const c = chosen; shown = false; picked(c) }
    function tap(f) { if (f.kind === "folder") { b.go(f.path); return } if (many) chosen = Shell.flip(chosen, f.path); else { chosen = [f.path] } }
    Keys.onEscapePressed: shown = false
    onShownChanged: Shell.choosing = shown
    Component.onDestruction: if (shown) Shell.choosing = false
    Connections { target: Drives; enabled: p.shown; function onOpened(path) { b.go(path) } }
    MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: w => w.accepted = true }
    Browser { id: b }
    Glass {
        tint: Theme.solid; radius: Theme.r(16); anchors.centerIn: parent; width: Math.min(760, parent.width - 40); height: Math.min(560, parent.height - 40)
        T { id: head; x: 22; y: 18; text: p.title; font.pixelSize: 18; font.weight: Font.DemiBold }
        Row {
            id: places
            x: 22; y: 52; spacing: 6; width: parent.width - 44
            Btn { label: "Up"; icon: "up"; enabled: b.canUp; onClicked: b.up() }
            Repeater { model: ["Pictures", "Downloads", "Desktop", "Documents"]; Btn { required property string modelData; label: modelData; onClicked: b.go(Desk.home + "/" + modelData) } }
            Repeater { model: Drives.list; Btn { required property var modelData; label: modelData.name; icon: "usb"; width: Math.min(implicitWidth, 170); onClicked: modelData.at ? b.go(modelData.at) : Drives.open(modelData.id) } }
        }
        T { id: where; x: 22; y: 92; width: parent.width - 44; text: b.path.replace(Desk.home, "Home"); quiet: true; font.pixelSize: 13; elide: Text.ElideMiddle }
        GridView {
            id: grid
            readonly property var list: b.items.filter(f => f.kind === "folder" || (p.ends.length ? p.ends.some(e => f.name.toLowerCase().endsWith(e)) : p.kinds.includes(f.kind)))
            anchors { left: parent.left; right: parent.right; top: where.bottom; bottom: foot.top; leftMargin: 18; rightMargin: 14; topMargin: 8; bottomMargin: 8 }
            clip: true; model: list; cellWidth: Math.floor(width / Math.max(2, Math.floor(width / 140))); cellHeight: 126; boundsBehavior: Flickable.StopAtBounds; activeFocusOnTab: true; keyNavigationEnabled: true
            Keys.onReturnPressed: if (currentItem) p.tap(list[currentIndex])
            Keys.onSpacePressed: if (currentItem) p.tap(list[currentIndex])
            ScrollBar.vertical: ScrollBar { contentItem: Rectangle { implicitWidth: 6; radius: 3; color: Theme.fill2 } }
            delegate: Press {
                id: d
                required property var modelData
                readonly property bool on: p.chosen.includes(modelData.path)
                width: GridView.view.cellWidth - 6; height: 120; label: modelData.name; radius: 10; ringInside: true; activeFocusOnTab: false
                Accessible.selected: on
                onClicked: p.tap(modelData)
                TapHandler { acceptedButtons: Qt.LeftButton; onDoubleTapped: if (d.modelData.kind !== "folder") { p.chosen = [d.modelData.path]; p.done() } }
                Rectangle { anchors.fill: parent; radius: 10; color: d.on ? Qt.alpha(Theme.on, .3) : d.hovered || d.GridView.isCurrentItem && grid.activeFocus ? Theme.fill2 : "transparent"; border.width: d.on ? 2 : 0; border.color: Theme.on }
                FileFace { kind: d.modelData.kind; path: d.modelData.path; name: d.modelData.name; size: 72; anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 10 } }
                T { text: d.modelData.name; font.pixelSize: 13; elide: Text.ElideMiddle; width: parent.width - 12; horizontalAlignment: Text.AlignHCenter; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 8 } }
            }
            T { visible: grid.count === 0; anchors.centerIn: parent; quiet: true; text: "Nothing here to choose." }
        }
        Row {
            id: foot
            anchors { right: parent.right; bottom: parent.bottom; margins: 18 } spacing: 8
            T { visible: p.many; quiet: true; text: p.chosen.length === 0 ? "Click the ones you want." : p.chosen.length + " chosen"; anchors.verticalCenter: parent.verticalCenter; rightPadding: 8 }
            Btn { label: "Cancel"; onClicked: p.shown = false }
            Btn { label: p.yes; main: true; enabled: p.chosen.length > 0; onClicked: p.done() }
        }
    }
}
