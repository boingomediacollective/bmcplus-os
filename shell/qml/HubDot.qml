import QtQuick
// A colored dot and what it stands for. The words always say it too.
Row {
    id: d
    property string tone               // good, wait, live or off
    property string text
    property int size: 14
    spacing: 9
    Rectangle { width: 8; height: 8; radius: 4; anchors.verticalCenter: parent.verticalCenter; color: ({ good: Theme.good, wait: Theme.light ? "#a86a00" : "#f0b14a", live: Theme.light ? "#c81e35" : "#ff5d6c" })[d.tone] ?? Theme.quiet }
    T { text: d.text; font.pixelSize: d.size; width: Math.min(implicitWidth, Math.max(0, d.width - 17)); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
}
