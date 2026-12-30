import QtQuick
// The name of the button it sits in, shown when the pointer rests there. The same look as IconBtn's.
Rectangle {
    id: t
    property Item of: parent
    property string text: ""
    visible: rest.shown && of.hovered && text !== ""; z: 50; radius: 6; color: Theme.solid; border.color: Theme.ring; width: words.implicitWidth + 16; height: 24
    x: Math.max(4 - of.mapToItem(null, 0, 0).x, Math.min((of.Window.width || 9999) - 4 - width - of.mapToItem(null, 0, 0).x, (of.width - width) / 2))
    y: of.height + 6
    T { id: words; text: t.text; font.pixelSize: 12; anchors.centerIn: parent }
    Timer { id: rest; property bool shown: false; interval: 600; running: t.of.hovered; onTriggered: shown = true }
    Connections { target: t.of; function onHoveredChanged() { if (!t.of.hovered) rest.shown = false } }
}
