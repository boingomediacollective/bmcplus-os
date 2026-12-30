import QtQuick
import BMC.System
// A desktop widget you can drag anywhere.
Glass {
    id: w
    property string key
    property real homeX
    property real homeY
    default property alias content: col.data
    property alias gap: col.spacing
    width: 264; height: col.implicitHeight + 30
    scale: Pref.widgetSize / 100; transformOrigin: Item.TopLeft
    x: Shell.spots[key]?.x ?? homeX
    y: Shell.spots[key]?.y ?? homeY
    Column { id: col; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16; topMargin: 14 } }
    DragHandler {
        id: drag
        enabled: !Pref.widgetLock
        cursorShape: Qt.ClosedHandCursor
        xAxis { minimum: 0; maximum: w.parent.width - w.width * w.scale }
        yAxis { minimum: 54; maximum: w.parent.height - w.height * w.scale }
        onActiveChanged: if (!active) { const s = Object.assign({}, Shell.spots); const step = parseInt(Pref.widgetGrid), near = v => step ? Math.round(v / step) * step : v; s[w.key] = { x: near(w.x), y: Math.max(54, near(w.y)) }; Shell.spots = s; w.x = Qt.binding(() => Shell.spots[w.key]?.x ?? w.homeX); w.y = Qt.binding(() => Shell.spots[w.key]?.y ?? w.homeY) }
    }
}
