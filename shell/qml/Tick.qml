import QtQuick
// A box to tick, with its words beside it.
Press {
    id: k
    property bool on: false
    implicitHeight: Math.max(24, words.implicitHeight)
    Accessible.role: Accessible.CheckBox
    Accessible.checked: on
    onClicked: on = !on
    Rectangle {
        width: 22; height: 22; radius: 6; color: k.on ? Theme.on : Theme.inputFill
        border.width: k.on ? 0 : 1.5; border.color: Theme.inputLine
        Glyph { visible: k.on; anchors.centerIn: parent; name: "check"; size: 16; color: Theme.pickInk }
    }
    T { id: words; x: 34; y: 2; width: k.width - 34; wrapMode: Text.WordWrap; text: k.label; font.weight: Font.Medium }
}
