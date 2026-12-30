import QtQuick
// One round button under a call, with its name below.
Press {
    id: b
    property string icon
    property bool on: true             // off is shown filled in, so a closed microphone can't be missed
    property bool stop: false
    property bool lit: false           // something of mine is out there right now
    property int size: 48
    property bool bare: false
    solid: true; radius: size / 2; ringInside: false
    width: bare ? size : Math.max(size, 74); height: bare ? size : size + 24
    opacity: enabled ? 1 : .4
    Rectangle {
        id: disc
        width: b.size; height: b.size; radius: width / 2; anchors.horizontalCenter: parent.horizontalCenter
        color: b.stop ? "#d92f45" : b.lit ? "#2168eb" : b.on ? Qt.rgba(.1, .13, .19, .86) : "#dfe5ef"
        border.width: b.stop || b.lit || !b.on ? 0 : 1; border.color: Qt.rgba(1, 1, 1, .22)
        opacity: b.down ? .75 : 1
        Rectangle { anchors.fill: parent; radius: width / 2; color: "white"; opacity: b.hovered ? .12 : 0 }
        Glyph { name: b.icon; size: Math.round(b.size * .42); color: b.stop || b.on || b.lit ? "#ffffff" : "#07101f"; anchors.centerIn: parent }
    }
    T { visible: !b.bare; text: b.label; color: "#e6ebf4"; font.pixelSize: 13; font.weight: Font.Medium; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom } }
}
