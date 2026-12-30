import QtQuick
import BMC.System
// Anything that can be clicked: mouse, keyboard and screen reader behave the same everywhere.
FocusScope {
    id: p
    property string label
    property bool hovered: hover.hovered
    property bool down: tap.pressed
    property real radius: 7
    property bool ringInside: false
    // Keeps the click to itself. Without it, whatever clickable thing lies behind is pressed too.
    property bool solid: false
    signal clicked()
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: clicked()
    Accessible.onToggleAction: clicked()
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
    Keys.onSpacePressed: clicked()
    property bool byKey: false
    Keys.onPressed: e => { byKey = true; e.accepted = false }
    onActiveFocusChanged: byKey = activeFocus && (Qt.platform.os !== "") && !tap.pressed && !hover.hovered
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; gesturePolicy: p.solid ? TapHandler.ReleaseWithinBounds : TapHandler.DragThreshold; onTapped: p.clicked() }
    Rectangle {
        visible: p.activeFocus && (p.byKey || Pref.focusRing)
        anchors.fill: parent; anchors.margins: p.ringInside ? 1 : -3
        radius: p.radius + (p.ringInside ? 0 : 3); color: "transparent"
        border.width: Pref.focusRing ? 4 : 2; border.color: Theme.focus; z: 9
    }
}
