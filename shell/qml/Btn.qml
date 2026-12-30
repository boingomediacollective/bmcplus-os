import QtQuick
Press {
    id: b
    property bool main: false
    property bool danger: false     // can’t be undone
    property bool big: false
    solid: true
    property string icon
    implicitWidth: row.implicitWidth + (big ? 40 : 26)
    implicitHeight: big ? 44 : 32
    radius: big ? 9 : 7
    opacity: enabled ? 1 : .45
    Rectangle {
        anchors.fill: parent; radius: b.radius
        color: b.danger ? "#d3303f" : b.main ? Theme.main : Theme.fill2
        opacity: b.down ? .75 : b.hovered ? .88 : 1
    }
    Row {
        id: row; anchors.centerIn: parent; spacing: 8
        Glyph { visible: b.icon; name: b.icon; size: 16; color: b.danger ? "white" : b.main ? Theme.mainInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
        T { text: b.label; font.weight: b.big ? Font.DemiBold : Font.Medium; font.pixelSize: b.big ? 15 : 14; color: b.danger ? "white" : b.main ? Theme.mainInk : Theme.ink }
    }
}
