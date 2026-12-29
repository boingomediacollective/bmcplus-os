import QtQuick
Press {
    id: n
    property string icon
    property string title
    property string body
    property double at: 0
    label: title + ". " + body
    height: Math.max(56, words.implicitHeight + 22); radius: 10; ringInside: true
    Rectangle { anchors.fill: parent; radius: 10; color: n.hovered ? Theme.fill2 : Theme.fill }
    Rectangle { x: 12; width: 32; height: 32; radius: 8; color: Theme.fill2; anchors.verticalCenter: parent.verticalCenter; Glyph { name: n.icon; anchors.centerIn: parent } }
    Column {
        id: words
        x: 56; width: parent.width - x - 14; anchors.verticalCenter: parent.verticalCenter; spacing: 2
        T { text: n.title; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
        T { text: n.body; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap }
    }
}
