import QtQuick
import BMC.System
// One picture at a time, with the rest of its folder a key press away.
FocusScope {
    id: v
    property string path
    property var others: []
    property real zoom: 1
    readonly property int at: others.indexOf(path)
    readonly property string title: path ? path.split("/").pop() : ""
    focus: true
    function show(file) { path = file; others = Files.beside(file); zoom = 1; forceActiveFocus() }
    function step(n) { if (others.length > 1) { path = others[(at + n + others.length) % others.length]; zoom = 1 } }
    function bin() {
        const next = others.length > 1 ? others[(at + 1) % others.length] : ""
        if (!path.startsWith(Desk.home + "/") || !Files.moveToTrash(path)) { Shell.notify("info", "Photos", "That picture couldn’t be moved to the trash."); return }
        Audio.play("trash")
        if (next) show(next); else { path = ""; others = [] }
    }
    Keys.onLeftPressed: step(-1)
    Keys.onRightPressed: step(1)
    Keys.onDeletePressed: if (path) bin()
    Keys.onPressed: e => { if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal) zoom = Math.min(8, zoom * 1.25); else if (e.key === Qt.Key_Minus) zoom = Math.max(1, zoom / 1.25); else if (e.key === Qt.Key_0) zoom = 1 }
    Rectangle { anchors.fill: parent; color: Theme.light ? "#e4ebf5" : "#07090e" }
    Browser { id: shelf; Component.onCompleted: go(Desk.home + "/Pictures") }
    Flickable {
        id: fl
        anchors { fill: parent; bottomMargin: 50 } clip: true; visible: v.path !== ""; contentWidth: width * v.zoom; contentHeight: height * v.zoom; interactive: v.zoom > 1; boundsBehavior: Flickable.StopAtBounds
        Image { width: fl.contentWidth; height: fl.contentHeight; source: v.path ? Desk.fileUrl(v.path) : ""; sourceSize: Qt.size(3840, 3840); fillMode: Image.PreserveAspectFit; asynchronous: true; autoTransform: true; mipmap: true; id: im }
    }
    WheelHandler { enabled: v.path !== ""; onWheel: e => v.zoom = Math.max(1, Math.min(8, v.zoom * (e.angleDelta.y > 0 ? 1.12 : 1 / 1.12))) }
    T { visible: im.status === Image.Error && v.path !== ""; text: "This picture couldn’t be opened."; anchors.centerIn: parent }
    // Nothing chosen yet: your pictures.
    GridView {
        visible: v.path === ""; anchors { fill: parent; margins: 14 } clip: true; cellWidth: 150; cellHeight: 140
        model: shelf.items.filter(i => i.kind === "picture" || i.folder)
        delegate: Press {
            id: pc
            required property var modelData
            width: 142; height: 132; label: modelData.name; radius: 10; onClicked: modelData.folder ? shelf.go(modelData.path) : v.show(modelData.path)
            Rectangle { anchors.fill: parent; radius: 10; color: pc.hovered ? Theme.fill2 : "transparent" }
            FileFace { size: 84; y: 10; kind: pc.modelData.kind; path: pc.modelData.path; name: pc.modelData.name; anchors.horizontalCenter: parent.horizontalCenter }
            T { text: pc.modelData.name; y: 104; x: 6; width: parent.width - 12; elide: Text.ElideMiddle; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 13 }
        }
        T { visible: parent.count === 0; quiet: true; text: "No pictures here yet. Press Print Screen to take a screenshot."; anchors.centerIn: parent }
    }
    Btn { visible: v.path === "" && shelf.canBack; label: "Back"; icon: "back"; x: 14; anchors { bottom: parent.bottom; bottomMargin: 12 } onClicked: shelf.back() }
    Item {
        visible: v.path !== ""; width: parent.width; height: 50; anchors.bottom: parent.bottom
        Rectangle { anchors.fill: parent; color: Theme.solid }
        Btn { x: 12; label: "All pictures"; icon: "grid"; anchors.verticalCenter: parent.verticalCenter; onClicked: { v.path = ""; v.forceActiveFocus() } }
        Row {
            anchors.centerIn: parent; spacing: 8
            Btn { icon: "back"; label: ""; Accessible.name: "Previous picture"; enabled: v.others.length > 1; onClicked: v.step(-1) }
            T { text: v.others.length ? (v.at + 1) + " of " + v.others.length : ""; quiet: true; anchors.verticalCenter: parent.verticalCenter }
            Btn { icon: "next"; label: ""; Accessible.name: "Next picture"; enabled: v.others.length > 1; onClicked: v.step(1) }
        }
        Row {
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } spacing: 8
            Btn { label: Math.round(v.zoom * 100) + "%"; onClicked: v.zoom = v.zoom > 1 ? 1 : 2 }
            Btn { label: ""; icon: "trash"; Accessible.name: "Move to trash"; onClicked: v.bin() }
        }
    }
}
