import QtQuick
import BMC.System
// One workspace, small: where each window is. Windows can be dragged to another one.
Press {
    id: m
    property var windows: []
    property bool here: false
    property bool still: false            // a saved layout: only a picture
    signal dropped(string id, point at)   // `at` in the coordinates of the scene
    radius: 9; ringInside: true; enabled: !still
    Rectangle { anchors.fill: parent; radius: 9; clip: true; color: Theme.light ? "#dbe4f3" : "#141b29"; border.width: m.here ? 2 : 1; border.color: m.here ? Theme.on : m.hovered ? Theme.quiet : Theme.ring }
    Repeater {
        model: m.windows
        Item {
            id: w
            required property var modelData
            readonly property real px: Math.max(0, Math.min(.92, modelData.x))
            readonly property real py: Math.max(0, Math.min(.88, modelData.y))
            x: 4 + px * (m.width - 8); y: 4 + py * (m.height - 8)
            width: Math.max(14, Math.min(1 - px, modelData.w) * (m.width - 8)); height: Math.max(12, Math.min(1 - py, modelData.h) * (m.height - 8))
            opacity: modelData.small ? .4 : 1; z: pull.active ? 9 : 0
            Rectangle { anchors.fill: parent; radius: 4; color: Theme.solid; border.width: 1; border.color: Theme.fill2 }
            AppIcon { app: w.modelData.app; size: Math.max(12, Math.min(30, parent.height - 6, parent.width - 6)); anchors.centerIn: parent }
            DragHandler { id: pull; enabled: !m.still; onActiveChanged: if (!active) { const p = w.mapToItem(null, w.width / 2, w.height / 2); m.dropped(w.modelData.id, p) } }
        }
    }
}
