import QtQuick
// A square button that is only a picture. Its label is read aloud and shown when the pointer rests on it.
Press {
    id: b
    property string icon
    property bool on: false
    property int size: 32
    width: size; height: size; opacity: enabled ? 1 : .35
    Accessible.checked: on
    Rectangle { anchors.fill: parent; radius: b.radius; color: b.on ? Theme.on : b.hovered ? Theme.fill2 : "transparent" }
    Glyph { name: b.icon; size: Math.round(b.size * .53); color: b.on ? Theme.pickInk : Theme.ink; anchors.centerIn: parent }
    Rectangle {
        visible: rest.shown && b.hovered; z: 50; radius: 6; color: Theme.solid; border.color: Theme.ring; width: tip.implicitWidth + 16; height: 24
        x: Math.max(4 - b.mapToItem(null, 0, 0).x, Math.min((b.Window.width || 9999) - 4 - width - b.mapToItem(null, 0, 0).x, (b.width - width) / 2))
        y: b.mapToItem(null, 0, 0).y > 60 ? -30 : b.height + 6
        T { id: tip; text: b.label; font.pixelSize: 12; anchors.centerIn: parent }
    }
    Timer { id: rest; property bool shown: false; interval: 600; running: b.hovered && b.label !== ""; onTriggered: shown = true }
    onHoveredChanged: if (!hovered) rest.shown = false
}
