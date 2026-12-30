import QtQuick
// The top of a page: its name, and its buttons on the right.
Item {
    id: h
    property string title
    default property alias content: row.data
    width: parent ? parent.width : 0; height: 40
    T { text: h.title; font.pixelSize: 22; font.weight: Font.DemiBold; width: parent.width - row.width - 20; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
    Row { id: row; spacing: 8; height: parent.height; anchors.right: parent.right }
}
