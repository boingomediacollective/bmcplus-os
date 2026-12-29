import QtQuick
// A desktop widget you can drag anywhere.
Glass {
    id: w
    property string key
    property real homeX
    property real homeY
    default property alias content: col.data
    property alias gap: col.spacing
    width: 264; height: col.implicitHeight + 30
    x: Shell.spots[key]?.x ?? homeX
    y: Shell.spots[key]?.y ?? homeY
    Column { id: col; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16; topMargin: 14 } }
    DragHandler {
        id: drag
        cursorShape: Qt.ClosedHandCursor
        xAxis { minimum: 0; maximum: w.parent.width - w.width }
        yAxis { minimum: 54; maximum: w.parent.height - w.height }
        onActiveChanged: if (!active) { const s = Object.assign({}, Shell.spots); s[w.key] = { x: w.x, y: w.y }; Shell.spots = s }
    }
}
