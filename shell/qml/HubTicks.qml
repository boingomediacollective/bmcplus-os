import QtQuick
// Labelled words to turn on and off, as many as fit.
Column {
    id: t
    property string label
    property string info
    property var options: []
    property var value: []
    signal picked()
    width: parent ? parent.width : 300; spacing: 8
    T { text: t.label; visible: text; font.pixelSize: 13; font.weight: Font.Medium }
    Flow {
        width: parent.width; spacing: 6
        Repeater {
            model: t.options
            Press {
                id: w
                required property string modelData
                readonly property bool on: t.value.includes(modelData)
                solid: true; label: modelData; height: 30; width: Math.min(t.width, tx.implicitWidth + 22)
                Accessible.role: Accessible.CheckBox; Accessible.checked: on
                onClicked: { t.value = on ? t.value.filter(x => x !== modelData) : t.value.concat([modelData]); t.picked() }
                Rectangle { anchors.fill: parent; radius: 7; color: w.on ? Theme.on : w.hovered ? Theme.fill2 : Theme.fill }
                T { id: tx; text: w.modelData; width: parent.width - 22; elide: Text.ElideRight; anchors.centerIn: parent; font.weight: Font.Medium; color: w.on ? Theme.pickInk : Theme.ink }
            }
        }
    }
    T { visible: text; text: t.info; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap }
}
