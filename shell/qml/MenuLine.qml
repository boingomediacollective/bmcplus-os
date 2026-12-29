import QtQuick
Press {
    id: m
    property string icon
    property string side
    width: parent ? parent.width : 200; height: 34; ringInside: true
    Rectangle { anchors.fill: parent; radius: 7; color: m.hovered ? Theme.fill2 : "transparent" }
    Row {
        x: 10; spacing: 12; anchors.verticalCenter: parent.verticalCenter
        Glyph { visible: m.icon; name: m.icon; size: 17; anchors.verticalCenter: parent.verticalCenter }
        T { text: m.label; anchors.verticalCenter: parent.verticalCenter }
    }
    T { text: m.side; quiet: true; font.pixelSize: 13; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } }
}
