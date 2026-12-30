import QtQuick
// A settings row: name, a short line under it, and one control on the right.
Item {
    id: l
    property string title
    property string info
    property bool first: false
    property string find              // more words the search in Settings knows it by
    default property alias content: slot.data
    width: parent ? parent.width : 0
    height: Math.max(texts.implicitHeight, slot.childrenRect.height) + 22
    Rectangle { visible: !l.first && l.y > 0; width: parent.width; height: 1; color: Theme.fill2 }
    Column {
        id: texts
        anchors { left: parent.left; right: slot.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
        spacing: 2
        T { text: l.title; font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
        T { visible: l.info; text: l.info; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap }
    }
    Item { id: slot; width: childrenRect.width; height: childrenRect.height; anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
}
