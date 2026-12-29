import QtQuick
import BMC.System
// Networks nearby, and the password for the one being joined.
Column {
    id: w
    property int most: 6
    property string joining
    // Changes only when something is really different, so a password being typed isn't wiped by the next look around.
    property string seen: ""
    readonly property var shown: seen ? JSON.parse(seen) : []
    function look() { const now = JSON.stringify(Net.on ? Net.networks.slice(0, most).map(n => ({ name: n.name, joined: n.joined, locked: n.locked })) : []); if (now !== seen && !(joining && !Net.current)) seen = now }
    Component.onCompleted: { look(); Net.refresh(true) }
    onVisibleChanged: { joining = ""; if (visible) Net.refresh(true) }
    Connections { target: Net; function onChanged() { if (Net.current && Net.current === w.joining) w.joining = ""; w.look() } }
    Repeater {
        model: w.shown
        Column {
            id: net
            required property var modelData
            width: w.width
            Press {
                id: row
                width: parent.width; height: 34; radius: 8; ringInside: true
                label: net.modelData.name + (net.modelData.joined ? ", connected" : net.modelData.locked ? ", locked" : ", open")
                onClicked: if (net.modelData.joined) return; else if (net.modelData.locked) { w.joining = net.modelData.name; Net.clearProblem(); key.forceActiveFocus() } else Net.join(net.modelData.name, "")
                Rectangle { anchors.fill: parent; radius: 8; color: row.hovered ? Theme.fill2 : "transparent" }
                Glyph { name: net.modelData.joined ? "check" : "wifi"; size: 17; x: 9; anchors.verticalCenter: parent.verticalCenter }
                T { text: net.modelData.name; x: 38; width: parent.width - 130; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                T { text: net.modelData.joined ? "Connected" : net.modelData.locked ? "Locked" : "Open"; quiet: true; font.pixelSize: 13; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } }
            }
            Item {
                visible: w.joining === net.modelData.name; width: parent.width; height: 48
                Field { id: key; label: "Wi-Fi password"; hint: "Password"; secret: true; width: parent.width - 84; height: 38; y: 4; onAccepted: Net.join(net.modelData.name, text) }
                Btn { label: "Join"; main: true; height: 38; width: 74; y: 4; anchors.right: parent.right; enabled: !Net.busy && key.text.length >= 8; onClicked: Net.join(net.modelData.name, key.text) }
            }
        }
    }
    T { visible: Net.available && Net.on && Net.networks.length === 0; quiet: true; text: "Looking for networks…"; topPadding: 6; bottomPadding: 6 }
    T { visible: Net.busy; quiet: true; text: "Connecting…"; topPadding: 6 }
    T { visible: Net.problem; text: Net.problem; color: Theme.error; width: parent.width; wrapMode: Text.WordWrap; topPadding: 6 }
}
