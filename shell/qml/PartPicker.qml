import QtQuick
import BMC.System
// The screen held still, to drag a box over the part you want.
Item {
    id: p
    property string picture
    signal done()
    property point from
    property point to
    property bool any: false
    readonly property rect box: Qt.rect(Math.min(from.x, to.x), Math.min(from.y, to.y), Math.abs(to.x - from.x), Math.abs(to.y - from.y))
    focus: true
    Keys.onEscapePressed: { Capture.forget(); done() }
    Keys.onReturnPressed: { Capture.keep(0, 0, 1, 1); done() }
    Image { id: im; anchors.fill: parent; source: Desk.fileUrl(p.picture); cache: false; smooth: false }
    component Shade: Rectangle { color: Qt.rgba(0, 0, 0, .5) }
    Shade { width: parent.width; height: p.any ? p.box.y : parent.height }
    Shade { visible: p.any; y: p.box.y + p.box.height; width: parent.width; height: parent.height - y }
    Shade { visible: p.any; y: p.box.y; height: p.box.height; width: p.box.x }
    Shade { visible: p.any; y: p.box.y; height: p.box.height; x: p.box.x + p.box.width; width: parent.width - x }
    Rectangle { visible: p.any; x: p.box.x - 2; y: p.box.y - 2; width: p.box.width + 4; height: p.box.height + 4; color: "transparent"; border.width: 2; border.color: "#dfe5ef" }
    Rectangle {
        visible: !p.any; radius: 12; color: "#10141f"; width: tx.implicitWidth + 36; height: 44; anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 70 }
        T { id: tx; text: "Drag over the part you want. Enter takes everything, Escape cancels."; color: "#f1f4f9"; anchors.centerIn: parent }
    }
    MouseArea {
        anchors.fill: parent; cursorShape: Qt.CrossCursor
        onPressed: m => { p.from = p.to = Qt.point(m.x, m.y); p.any = true }
        onPositionChanged: m => p.to = Qt.point(m.x, m.y)
        onReleased: {
            if (p.box.width < 5 || p.box.height < 5) { p.any = false; return }
            Capture.keep(p.box.x / p.width, p.box.y / p.height, p.box.width / p.width, p.box.height / p.height)
            p.done()
        }
    }
}
