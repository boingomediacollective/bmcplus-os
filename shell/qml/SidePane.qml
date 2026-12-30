import QtQuick
// The darker strip down the left side of an app.
Rectangle {
    default property alias content: inner.data
    width: 208; height: parent ? parent.height : 0; color: Theme.fill
    Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Theme.fill2 }
    Item { id: inner; anchors { fill: parent; margins: 10 } }
}
