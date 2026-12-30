import QtQuick
import BMC.System
// Every background to pick from: the ones that came with bmcOS, a plain color, and the founder's own pictures.
Column {
    id: l
    property bool yours: true
    signal wants()                   // the "Add pictures" tile was pressed
    spacing: 10
    Grid {
        id: g
        width: parent.width; spacing: 10; columns: width > 560 ? 4 : 3
        readonly property real wide: (width - spacing * (columns - 1)) / columns
        component Tile: Press {
            id: t
            property bool on
            property string name
            property string picture
            property bool gone: false
            width: g.wide; height: width * .6 + 28; radius: 10; label: name + " background"
            Accessible.role: Accessible.RadioButton; Accessible.checked: on
            Rectangle { anchors.fill: parent; radius: 10; color: t.hovered ? Theme.fill2 : Theme.fill; border.width: t.on ? 2 : 0; border.color: Theme.on }
            Image { visible: t.picture !== ""; x: 5; y: 5; width: parent.width - 10; height: parent.height - 32; fillMode: Image.PreserveAspectCrop; source: t.picture; sourceSize.width: 400; asynchronous: true; autoTransform: true; clip: true; onStatusChanged: t.gone = status === Image.Error }
            T { text: t.name; font.pixelSize: 13; font.weight: Font.Medium; x: 8; width: parent.width - 16; elide: Text.ElideMiddle; anchors { bottom: parent.bottom; bottomMargin: 6 } }
        }
        Repeater { model: Shell.walls; Tile { required property var modelData; name: modelData.name; on: Shell.wall === modelData.id; picture: Theme.pic("walls/" + modelData.id + "-small.jpg"); onClicked: Shell.wall = modelData.id } }
        Tile { visible: l.yours; name: "Plain color"; on: Shell.wall === "plain"; onClicked: Shell.wall = "plain"; Rectangle { x: 5; y: 5; width: parent.width - 10; height: parent.height - 32; radius: 6; color: Pref.plainColor } }
        Repeater {
            model: Pref.ownWalls
            Tile {
                id: o
                required property string modelData
                visible: !gone
                name: modelData.split("/").pop().replace(/ [0-9a-f]{6}\.\w+$/, ""); on: Shell.wall === "own" && Pref.ownWall === modelData; picture: Desk.fileUrl(modelData)
                onClicked: Shell.showWall(modelData)
                Press { visible: l.yours && (o.hovered || activeFocus); width: 26; height: 26; radius: 13; solid: true; label: "Remove " + o.name; anchors { right: parent.right; top: parent.top; margins: 9 } onClicked: { if (o.on) Shell.wall = "dark"; Store.dropWall(o.modelData) } Rectangle { anchors.fill: parent; radius: 13; color: "#c0101420" } Glyph { name: "close"; size: 13; color: "#ffffff"; anchors.centerIn: parent } }
            }
        }
        Tile { name: Shell.waiting ? "Adding…" : "Add pictures"; enabled: !Shell.waiting; onClicked: l.wants(); Glyph { name: "plus"; size: 26; color: Theme.quiet; anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter; verticalCenterOffset: -12 } } }
    }
}
