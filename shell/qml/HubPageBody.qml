import QtQuick
import QtQuick.Controls.Basic
// A scrolling page with even edges.
Flickable {
    id: p
    property var app
    default property alias content: col.data
    property alias gap: col.spacing
    readonly property real wide: col.width
    contentHeight: col.implicitHeight + 48; boundsBehavior: Flickable.StopAtBounds; clip: true
    ScrollBar.vertical: ScrollBar {}
    Column { id: col; x: 24; y: 14; width: p.width - 48; spacing: 16 }
}
