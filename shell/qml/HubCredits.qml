import QtQuick
import "hub.js" as Words
// Who made it: a role and a name on each line, in order. value: [{role, name}]
Column {
    id: c
    property var value: []
    signal touched()
    width: parent ? parent.width : 300; spacing: 8
    function set(i, patch) { value[i] = Object.assign({}, value[i], patch); touched() }   // keeps the boxes as they are while typing
    T { text: "Credits"; font.pixelSize: 13; font.weight: Font.Medium }
    Repeater {
        model: c.value
        Row {
            id: line
            required property var modelData
            required property int index
            width: c.width; spacing: 6
            HubPick { width: 150; options: (Words.CREDIT_ROLES.includes(line.modelData.role) || !line.modelData.role ? Words.CREDIT_ROLES : [line.modelData.role].concat(Words.CREDIT_ROLES)).map(r => ({ id: r, name: r })); value: line.modelData.role; onPicked: id => c.set(line.index, { role: id }) }
            HubWell { width: parent.width - 150 - 2 * 6 - 42; hint: "Name"; most: 80; text: line.modelData.name; onTyped: c.set(line.index, { name: text }) }
            Btn { height: 38; label: ""; icon: "close"; Accessible.name: "Remove " + line.modelData.name; onClicked: { c.value = c.value.filter((x, i) => i !== line.index); c.touched() } }
        }
    }
    Btn { label: "Add a person"; icon: "plus"; onClicked: { c.value = c.value.concat([{ role: c.value.length ? c.value[c.value.length - 1].role : "Director", name: "" }]); c.touched() } }
}
