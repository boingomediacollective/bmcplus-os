import QtQuick
Press {
    id: s
    property bool on: false
    signal flipped(bool on)
    width: 40; height: 24; radius: 12; solid: true
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: on
    onClicked: flipped(!on)
    Rectangle { anchors.fill: parent; radius: 12; color: s.on ? Theme.on : Theme.light ? "#8495b0" : "#5d687c" }
    Rectangle {
        width: 18; height: 18; radius: 9; y: 3; x: s.on ? 19 : 3
        color: s.on ? Theme.pickInk : "#ffffff"
        Behavior on x { NumberAnimation { duration: Theme.quick; easing.type: Easing.OutCubic } }
    }
}
