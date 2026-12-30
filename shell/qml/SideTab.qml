import QtQuick
// One line in an app's side list.
Press {
    id: n
    property string icon
    property string side
    property bool on: false
    width: parent ? parent.width : 180; height: 34; ringInside: true
    Accessible.role: Accessible.PageTab; Accessible.selected: on
    Rectangle { anchors.fill: parent; radius: 7; color: n.on ? Theme.on : n.hovered ? Theme.fill2 : "transparent" }
    Glyph { visible: n.icon !== ""; name: n.icon; size: 17; x: 10; color: n.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
    T { text: n.label; x: n.icon ? 38 : 12; width: parent.width - x - tail.width - 16; elide: Text.ElideRight; font.weight: n.on ? Font.DemiBold : Font.Normal; color: n.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
    T { id: tail; text: n.side; font.pixelSize: 13; color: n.on ? Theme.pickInk : Theme.quiet; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } }
}
