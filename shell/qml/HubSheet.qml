import QtQuick
import QtQuick.Controls.Basic
// A form that slides in from the right, with Cancel and one main button.
Rectangle {
    id: s
    property string title
    property string yes: "Save"
    property string problem
    property bool busy: false
    property bool fits: true           // the main button works
    property bool dirty: false
    default property alias content: col.data
    property alias extra: more.data
    signal go()
    signal closed()
    anchors.fill: parent; color: Qt.rgba(0, 0, 0, .45)
    focus: true
    function leave() { if (busy) return; if (dirty) sure.shown = true; else closed() }
    function fail(text) { busy = false; problem = text }
    Keys.onEscapePressed: leave()
    Shortcut { sequence: "Ctrl+S"; onActivated: if (s.fits && !s.busy) s.go() }
    Component.onCompleted: { forceActiveFocus(); dirty = false }
    MouseArea { anchors.fill: parent; hoverEnabled: true; onClicked: s.leave(); onWheel: {} }
    Rectangle {
        id: panel
        width: Math.min(480, parent.width - 60); height: parent.height; color: Theme.solid; x: parent.width - width
        NumberAnimation on x { from: s.width; to: s.width - panel.width; duration: Theme.quick; easing.type: Easing.OutCubic }
        MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: {} }
        Rectangle { width: 1; height: parent.height; color: Theme.ring }
        T { text: s.title; x: 24; y: 20; width: parent.width - 90; elide: Text.ElideRight; font.pixelSize: 20; font.weight: Font.DemiBold }
        Btn { label: ""; icon: "close"; Accessible.name: "Close"; y: 16; anchors { right: parent.right; rightMargin: 16 } onClicked: s.leave() }
        Flickable {
            id: fl
            anchors { fill: parent; topMargin: 64; bottomMargin: 64 } clip: true; contentHeight: col.implicitHeight + 32; boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            Column { id: col; x: 24; y: 4; width: parent.width - 48; spacing: 18; enabled: !s.busy; opacity: s.busy ? .6 : 1 }
            // Tabbing to something out of view brings it into view.
            readonly property Item focused: s.Window.activeFocusItem
            onFocusedChanged: {
                let up = focused; while (up && up !== col) up = up.parent
                if (!up) return
                const y = focused.mapToItem(col, 0, 0).y
                if (y < contentY + 10) contentY = Math.max(0, y - 40); else if (y + focused.height > contentY + height - 10) contentY = Math.min(Math.max(0, contentHeight - height), y + focused.height - height + 40)
            }
        }
        Rectangle { y: parent.height - 64; width: parent.width; height: 1; color: Theme.fill2 }
        Row { id: more; x: 24; spacing: 8; anchors { bottom: parent.bottom; bottomMargin: 16 } visible: !s.problem }
        T { visible: s.problem; text: s.problem; color: Theme.error; x: 24; width: panel.width - 230; height: 64; y: parent.height - 64; verticalAlignment: Text.AlignVCenter; wrapMode: Text.WordWrap; font.pixelSize: 13; maximumLineCount: 3; elide: Text.ElideRight }
        Row {
            spacing: 8; anchors { right: parent.right; rightMargin: 20; bottom: parent.bottom; bottomMargin: 16 }
            Btn { label: "Cancel"; enabled: !s.busy; onClicked: s.leave() }
            Btn { label: s.busy ? "Saving…" : s.yes; main: true; enabled: s.fits && !s.busy; onClicked: { s.problem = ""; s.go() } }
        }
    }
    Ask { id: sure; shown: false; title: "Leave without saving?"; body: "What you changed here will be lost."; yes: "Leave"; onAnswered: ok => { shown = false; if (ok) s.closed(); else s.forceActiveFocus() } }
}
