import QtQuick
import BMC.System
// One sheet of BMC+ glass. In the full look the window manager blurs what is behind it.
Rectangle {
    id: g
    property color tint: Theme.glass
    property bool live: false          // blur behind (only for sheets that sit alone in their window)
    radius: Theme.r(14)
    color: tint
    border.width: 1
    border.color: Theme.ring
    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
        height: Math.min(parent.height - 2, 130)
        topLeftRadius: g.topLeftRadius; topRightRadius: g.topRightRadius
        bottomLeftRadius: g.height < 132 ? g.bottomLeftRadius : 0
        bottomRightRadius: g.height < 132 ? g.bottomRightRadius : 0
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.sheen }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    function reblur() {
        if (!Window.window || !live) return
        const p = mapToItem(null, 0, 0)
        if (Theme.full) Desk.blur(Window.window, p.x, p.y, width, height, radius)
        else Desk.blur(Window.window, 0, 0, 0, 0, 0)
    }
    onWidthChanged: Qt.callLater(reblur)
    onHeightChanged: Qt.callLater(reblur)
    Component.onCompleted: Qt.callLater(reblur)
    Connections { target: Theme; function onFullChanged() { g.reblur() } }
    onRadiusChanged: Qt.callLater(reblur)
}
