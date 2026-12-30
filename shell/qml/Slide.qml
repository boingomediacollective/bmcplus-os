import QtQuick
import BMC.System
// A slider from 0 to 1.
FocusScope {
    id: s
    property string label
    property real value: 0
    property real step: .05
    property bool wheels: true         // turning the wheel over it moves it; not on pages that scroll
    property bool bare: false          // something else draws the track
    signal moved(real v)
    implicitWidth: 200; implicitHeight: 28
    activeFocusOnTab: true
    Accessible.role: Accessible.Slider
    Accessible.name: label
    Accessible.onIncreaseAction: go(value + step)
    Accessible.onDecreaseAction: go(value - step)
    readonly property real minimumValue: 0     // the screen reader asks for these by name
    readonly property real maximumValue: 1
    readonly property real stepSize: step
    function go(v) { moved(Math.max(0, Math.min(1, v))) }
    Keys.onPressed: e => { if (e.key === Qt.Key_Home) go(0); else if (e.key === Qt.Key_End) go(1); else return; e.accepted = true }
    Keys.onDownPressed: go(value - step)
    Keys.onUpPressed: go(value + step)
    Keys.onLeftPressed: go(value - step)
    Keys.onRightPressed: go(value + step)
    Rectangle { id: track; visible: !s.bare; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: Theme.fill2 }
    Rectangle { visible: !s.bare; anchors.verticalCenter: parent.verticalCenter; width: knob.x + 9; height: 4; radius: 2; color: Theme.main }
    Rectangle {
        id: knob
        x: s.value * (s.width - width); anchors.verticalCenter: parent.verticalCenter
        width: 18; height: 18; radius: 9; color: Theme.main
        border.width: s.activeFocus ? (Pref.focusRing ? 4 : 2) : s.bare ? 2 : 0; border.color: s.activeFocus ? Theme.focus : Theme.mainInk
    }
    MouseArea {
        anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
        function at(m) { s.go((m.x - 13) / (s.width - 18)) }
        onPressed: m => at(m)
        onPositionChanged: m => at(m)
        onWheel: w => s.wheels || s.activeFocus ? s.go(s.value + (w.angleDelta.y > 0 ? s.step : -s.step)) : w.accepted = false
    }
}
