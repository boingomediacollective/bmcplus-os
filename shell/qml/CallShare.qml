import QtQuick
import QtQuick.Controls.Basic as C
import BMC.System
// What to show the other laptop: a whole screen or one window.
Rectangle {
    id: c
    property bool shown: false
    property bool sound: Desk.load("callSound", false)
    property var screens: []
    property var windows: []
    signal gone()
    onShownChanged: if (shown) { screens = Talk.screens(); windows = Programs.windows().filter(w => w.name); forceActiveFocus() }
    visible: shown; anchors.fill: parent; color: Qt.rgba(0, 0, 0, .55)
    Keys.onEscapePressed: shown = false
    MouseArea { anchors.fill: parent; hoverEnabled: true; onClicked: c.shown = false; onWheel: {} }
    Glass {
        tint: Theme.solid; radius: 16; width: Math.min(540, parent.width - 40); height: Math.min(parent.height - 40, col.implicitHeight + 44); anchors.centerIn: parent
        MouseArea { anchors.fill: parent }
        Column {
            id: col
            x: 22; y: 22; width: parent.width - 44; spacing: 12
            T { text: "What do you want to show?"; font.pixelSize: 18; font.weight: Font.DemiBold }
            Flickable {
                width: parent.width; height: Math.min(c.height - 220, contentHeight); contentHeight: flow.height; clip: true; boundsBehavior: Flickable.StopAtBounds; C.ScrollBar.vertical: C.ScrollBar {}
                Flow {
                    id: flow
                    width: parent.width; spacing: 8
                    component Choice: Press {
                        id: k
                        property string icon
                        property string about
                        solid: true; width: (flow.width - 8) / 2; height: 62; radius: 10; ringInside: true
                        Rectangle { anchors.fill: parent; radius: 10; color: k.hovered ? Theme.fill2 : Theme.fill }
                        Glyph { name: k.icon; x: 16; size: 22; anchors.verticalCenter: parent.verticalCenter }
                        Column { x: 52; width: parent.width - 62; anchors.verticalCenter: parent.verticalCenter
                            T { text: k.label; font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
                            T { text: k.about; quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
                    }
                    Repeater { model: c.screens; Choice { required property var modelData; required property int index; icon: "screen"; label: modelData.name; about: "Everything on it, also pop-ups"; onClicked: { c.shown = false; Talk.showScreen(index, c.sound) } } }
                    Repeater { model: c.windows; Choice { required property var modelData; icon: "window"; label: modelData.name; about: "Only this window"; onClicked: { c.shown = false; Talk.showWindow(modelData.id, modelData.name, modelData.width, modelData.height, c.sound) } } }
                }
            }
            Item { width: parent.width; height: 34
                Column { anchors.verticalCenter: parent.verticalCenter; T { text: "Share the laptop’s sound too"; font.weight: Font.Medium } T { text: "Videos and music, never this call"; quiet: true; font.pixelSize: 13 } }
                Switch { on: c.sound; label: "Share the laptop’s sound too"; anchors { right: parent.right; verticalCenter: parent.verticalCenter } onFlipped: v => { c.sound = v; Desk.save("callSound", v) } } }
            Btn { label: "Cancel"; anchors.right: parent.right; onClicked: c.shown = false }
        }
    }
}
