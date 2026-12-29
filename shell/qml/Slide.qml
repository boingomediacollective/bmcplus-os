import QtQuick
// A slider from 0 to 1.
FocusScope {
    id: s
    property string label
    property real value: 0
    property real step: .05
    signal moved(real v)
    implicitWidth: 200; implicitHeight: 28
    activeFocusOnTab: true
    Accessible.role: Accessible.Slider
    Accessible.name: label
    function go(v) { moved(Math.max(0, Math.min(1, v))) }
    Keys.onLeftPressed: go(value - step)
    Keys.onRightPressed: go(value + step)
    Rectangle { id: track; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: Theme.fill2 }
    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: knob.x + 9; height: 4; radius: 2; color: Theme.main }
    Rectangle {
        id: knob
        x: s.value * (s.width - width); anchors.verticalCenter: parent.verticalCenter
        width: 18; height: 18; radius: 9; color: Theme.main
        border.width: s.activeFocus ? 2 : 0; border.color: Theme.focus
    }
    MouseArea {
        anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
        function at(m) { s.go((m.x - 13) / (s.width - 18)) }
        onPressed: m => at(m)
        onPositionChanged: m => at(m)
        onWheel: w => s.go(s.value + (w.angleDelta.y > 0 ? s.step : -s.step))
    }
}
