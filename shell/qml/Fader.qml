import QtQuick
// One channel of the power mixer: a platinum fader for how much an app gets, next to a meter of what it uses.
FocusScope {
    id: f
    property string label
    property real level: .5
    property real use: 0
    signal moved(real v)
    implicitWidth: 56; implicitHeight: 176
    activeFocusOnTab: true
    Accessible.role: Accessible.Slider
    Accessible.name: label
    function go(v) { v = Math.max(0, Math.min(1, v)); moved(Math.abs(v - .5) < .04 ? .5 : v) }
    Keys.onUpPressed: go(level + .1)
    Keys.onDownPressed: go(level - .1)
    readonly property real cap: 26
    readonly property real run: height - cap
    // The slot, with a mark at the middle where every app starts
    Rectangle { x: 18; width: 6; height: parent.height; radius: 3; color: Theme.light ? "#c3cedf" : "#05070c"; border.width: 1; border.color: Theme.ring }
    Rectangle { x: 10; width: 22; height: 1; y: f.height / 2; color: Theme.quiet; opacity: .6 }
    Rectangle { x: 19; width: 4; radius: 2; y: knob.y + f.cap / 2; height: f.height - y - 1; color: Theme.main; opacity: .5 }
    // What the app is using this second
    Column {
        x: 44; spacing: 3
        Repeater {
            model: 18
            Rectangle {
                required property int index
                width: 8; height: (f.height - 17 * 3) / 18; radius: 1.5
                color: f.use * 18 > 17 - index + .15 ? Theme.on : Theme.fill2
                Behavior on color { ColorAnimation { duration: Theme.quick } }
            }
        }
    }
    Rectangle {
        id: knob
        width: 42; height: f.cap; radius: 5; y: (1 - f.level) * f.run
        border.width: f.activeFocus ? 2 : 1; border.color: f.activeFocus ? Theme.focus : "#5d6778"
        Behavior on y { enabled: !drag.pressed; NumberAnimation { duration: Theme.quick; easing.type: Easing.OutCubic } }
        gradient: Gradient {
            GradientStop { position: 0; color: "#fbfcff" }
            GradientStop { position: .42; color: "#b9c2d0" }
            GradientStop { position: .56; color: "#8a95a8" }
            GradientStop { position: 1; color: "#d9dfe9" }
        }
        Rectangle { width: parent.width - 10; height: 2; anchors.centerIn: parent; color: "#1a2233" }
    }
    MouseArea {
        id: drag
        x: 0; width: 42; height: parent.height; cursorShape: Qt.PointingHandCursor; preventStealing: true
        function at(m) { f.go(1 - (m.y - f.cap / 2) / f.run) }
        onPressed: m => { f.forceActiveFocus(); at(m) }
        onPositionChanged: m => at(m)
        onDoubleClicked: f.go(.5)
        onWheel: w => f.go(f.level + (w.angleDelta.y > 0 ? .1 : -.1))
    }
}
