import QtQuick
// A button with words on the dark of a call, in either look.
Press {
    id: b
    property bool main: false
    property bool stop: false
    solid: true; width: t.implicitWidth + 28; height: 34; radius: 8
    Rectangle { anchors.fill: parent; radius: 8; color: b.stop ? "#d92f45" : b.main ? "#dfe5ef" : Qt.rgba(1, 1, 1, .14); opacity: b.down ? .75 : b.hovered ? .88 : 1 }
    T { id: t; text: b.label; anchors.centerIn: parent; font.weight: Font.DemiBold; color: b.main && !b.stop ? "#07101f" : "#ffffff" }
}
