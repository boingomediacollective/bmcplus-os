import QtQuick
// A colored dot and what it stands for. The words always say it too.
Item {
    id: d
    property string tone               // good, wait, live or off
    property string text
    property int size: 14
    implicitWidth: words.implicitWidth + 17; implicitHeight: words.implicitHeight
    Rectangle { width: 8; height: 8; radius: 4; anchors.verticalCenter: parent.verticalCenter; color: ({ good: Theme.good, wait: Theme.light ? "#a86a00" : "#f0b14a", live: Theme.light ? "#c81e35" : "#ff5d6c" })[d.tone] ?? Theme.quiet }
    T { id: words; x: 17; width: d.width - 17; text: d.text; font.pixelSize: d.size; elide: Text.ElideRight }
}
