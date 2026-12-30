import QtQuick
// Pick one of a few. options: [{id, name}]
Row {
    id: c
    property var options: []
    property string value
    signal picked(string id)
    spacing: 4
    Repeater {
        model: c.options
        Press {
            required property var modelData
            readonly property bool on: c.value === modelData.id
            label: modelData.name; solid: true
            width: t.implicitWidth + 22; height: 30
            Accessible.role: Accessible.RadioButton
            Accessible.checked: on
            onClicked: c.picked(modelData.id)
            Rectangle { anchors.fill: parent; radius: 7; color: parent.on ? Theme.on : parent.hovered ? Theme.fill2 : Theme.fill }
            T { id: t; anchors.centerIn: parent; text: parent.label; font.weight: Font.Medium; color: parent.on ? Theme.pickInk : Theme.ink }
        }
    }
}
