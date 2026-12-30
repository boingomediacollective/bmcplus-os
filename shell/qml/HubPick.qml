import QtQuick
import QtQuick.Controls.Basic
// Labelled drop-down. options: [{id, name}]
Column {
    id: p
    property string label
    property string info
    property var options: []
    property string value
    signal picked(string id)
    width: parent ? parent.width : 300; spacing: 6
    T { text: p.label; visible: text; font.pixelSize: 13; font.weight: Font.Medium }
    ComboBox {
        id: c
        width: parent.width; implicitHeight: 38; model: p.options; textRole: "name"; valueRole: "id"
        currentIndex: Math.max(0, p.options.findIndex(o => o.id === p.value))
        onActivated: i => { p.value = p.options[i].id; p.picked(p.value) }
        Accessible.name: p.label
        background: Rectangle { radius: 8; color: Theme.inputFill; border.width: c.visualFocus || c.popup.visible ? 2 : 1; border.color: c.visualFocus || c.popup.visible ? "#6ea8ff" : Qt.alpha(Theme.inputLine, .55) }
        contentItem: T { text: c.displayText; font.pixelSize: 15; leftPadding: 12; rightPadding: 34; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight }
        indicator: Glyph { name: "next"; rotation: 90; size: 15; color: Theme.quiet; x: c.width - 28; anchors.verticalCenter: c.verticalCenter }
        delegate: ItemDelegate {
            id: line
            required property var modelData
            required property int index
            width: c.width - 12; height: 34; highlighted: c.highlightedIndex === index
            contentItem: T { text: line.modelData.name; font.weight: c.currentIndex === line.index ? Font.DemiBold : Font.Normal; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight }
            background: Rectangle { radius: 6; color: line.highlighted ? Theme.fill2 : "transparent" }
        }
        popup: Popup {
            y: c.height + 4; width: c.width; height: Math.min(300, list.contentHeight + 12); padding: 6
            background: Rectangle { radius: 10; color: Theme.light ? "#ffffff" : "#1a2030"; border.color: Theme.ring }
            contentItem: ListView { id: list; clip: true; model: c.popup.visible ? c.delegateModel : null; currentIndex: c.highlightedIndex; ScrollBar.vertical: ScrollBar {} }
        }
    }
    T { visible: text; text: p.info; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap }
}
