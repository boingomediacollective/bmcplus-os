import QtQuick
import QtQuick.Controls.Basic
import BMC.System
// One of many, in a list that drops down. options: [{id, name}]. Long lists can be searched.
Press {
    id: p
    property var options: []
    property var value
    property string hint: "Choose"
    signal picked(var id)
    readonly property var now: options.find(o => o.id === value)
    width: Math.min(260, Math.max(130, t.implicitWidth + 50)); height: 32; solid: true
    Accessible.role: Accessible.ComboBox
    Accessible.description: now?.name ?? hint
    onClicked: drop.visible ? drop.close() : drop.open()
    Keys.onUpPressed: step(-1)
    Keys.onDownPressed: step(1)
    function step(n) { const i = options.findIndex(o => o.id === value) + n; if (i >= 0 && i < options.length) picked(options[i].id) }
    Rectangle { anchors.fill: parent; radius: 7; color: p.hovered || drop.visible ? Theme.fill2 : Theme.fill; border.width: 1; border.color: Theme.ring }
    T { id: t; text: p.now?.name ?? p.hint; font.weight: Font.Medium; x: 12; width: Math.min(implicitWidth, p.width - 42); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
    Glyph { name: "next"; size: 13; rotation: 90; color: Theme.quiet; anchors { right: parent.right; rightMargin: 11; verticalCenter: parent.verticalCenter } }
    Popup {
        id: drop
        readonly property bool long_: p.options.length > 12
        readonly property var shown: { const q = look.text.toLowerCase(); return q ? p.options.filter(o => o.name.toLowerCase().includes(q)) : p.options }
        popupType: Popup.Window; padding: 6; y: p.height + 4; x: p.width - width
        width: Math.max(p.width, long_ ? 300 : 200); height: Math.min(340, shown.length * 32 + 12 + (long_ ? 44 : 0))
        background: Rectangle { radius: 11; color: Theme.solid; border.color: Theme.ring }
        onOpened: { look.text = ""; list.currentIndex = Math.max(0, p.options.findIndex(o => o.id === p.value)); list.positionViewAtIndex(list.currentIndex, ListView.Center); long_ ? look.forceActiveFocus() : list.forceActiveFocus() }
        onClosed: p.forceActiveFocus()
        contentItem: Item {
            Field { id: look; visible: drop.long_; width: parent.width; height: 36; big: 14; label: "Search the list"; hint: "Search"; onAccepted: if (drop.shown.length) list.choose(drop.shown[0]); Keys.onDownPressed: list.forceActiveFocus() }
            ListView {
                id: list
                anchors { fill: parent; topMargin: drop.long_ ? 44 : 0 } clip: true; model: drop.shown; keyNavigationEnabled: true; boundsBehavior: Flickable.StopAtBounds
                function choose(o) { drop.close(); p.picked(o.id) }
                Keys.onReturnPressed: if (currentIndex >= 0) choose(drop.shown[currentIndex])
                Keys.onSpacePressed: if (currentIndex >= 0) choose(drop.shown[currentIndex])
                ScrollBar.vertical: ScrollBar { policy: drop.shown.length * 32 > list.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff; contentItem: Rectangle { implicitWidth: 5; radius: 3; color: Theme.fill2 } }
                delegate: Press {
                    id: o
                    required property var modelData
                    required property int index
                    readonly property bool on: modelData.id === p.value
                    width: list.width; height: 32; label: modelData.name; activeFocusOnTab: false; ringInside: true
                    Accessible.role: Accessible.ListItem; Accessible.selected: on
                    onClicked: list.choose(modelData)
                    Rectangle { anchors.fill: parent; radius: 7; color: o.hovered || o.ListView.isCurrentItem ? Theme.fill2 : "transparent" }
                    Glyph { visible: o.on; name: "check"; size: 15; x: 8; anchors.verticalCenter: parent.verticalCenter }
                    T { text: o.modelData.name; x: 32; width: parent.width - 40; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                }
            }
        }
    }
}
