import QtQuick
import QtQuick.Controls.Basic
import BMC.System
import "hub.js" as Words
// Everyone with a BMC+ account.
Item {
    id: p
    property var app
    property string query
    property string show: "all"
    readonly property var all: HubData.accounts ?? []
    readonly property var list: all.filter(a => (show === "all" || (show === "team" ? a.role !== "viewer" : show === "off" ? a.suspended : !a.confirmed)) && Words.matches(query, [a.name, a.email]))
    Component.onCompleted: HubData.loadAccounts()
    Column {
        id: headPart
        x: 24; y: 14; width: parent.width - 48; spacing: 14
        HubHead { title: "Accounts"; Btn { height: 38; label: "Invite someone"; main: true; onClicked: p.app.edit("invite") } }
        Item { width: parent.width; height: 38
            Chips { value: p.show; anchors.verticalCenter: parent.verticalCenter; onPicked: id => p.show = id
                options: [{ id: "all", name: "Everyone" + (p.all.length ? " (" + p.all.length + ")" : "") }, { id: "team", name: "Team" }, { id: "off", name: "Suspended" }, { id: "new", name: "Not confirmed" }] }
            HubWell { width: Math.min(240, parent.width * .3); anchors.right: parent.right; hint: "Search"; text: p.query; onTyped: p.query = text } }
        T { visible: HubData.accounts === null || !p.list.length; quiet: true; text: HubData.accounts === null ? "Getting the accounts…" : p.query ? "Nobody matches." : "Nobody here." }
    }
    ListView {
        anchors { left: parent.left; right: parent.right; top: headPart.bottom; bottom: parent.bottom; leftMargin: 24; rightMargin: 12; topMargin: 6 }
        clip: true; model: p.list; bottomMargin: 24; ScrollBar.vertical: ScrollBar {}
        delegate: Press {
            id: r
            required property var modelData
            required property int index
            width: ListView.view.width - 12; height: 58; radius: 8; ringInside: true; label: modelData.name || modelData.email; onClicked: p.app.edit("person", modelData)
            Rectangle { visible: r.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
            Rectangle { anchors { fill: parent; topMargin: 1 } radius: 8; color: r.hovered ? Theme.fill : "transparent" }
            Rectangle { x: 8; width: 36; height: 36; radius: 18; color: Theme.fill2; anchors.verticalCenter: parent.verticalCenter; T { text: (r.label[0] ?? "?").toUpperCase(); font.weight: Font.DemiBold; anchors.centerIn: parent } }
            Column { x: 58; width: parent.width - x - 250; spacing: 2; anchors.verticalCenter: parent.verticalCenter
                T { text: (r.modelData.name || "No name") + (r.modelData.id === Session.userId ? " (you)" : ""); width: parent.width; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.Medium }
                T { text: r.modelData.email; quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
            HubDot { width: 220; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                tone: r.modelData.suspended ? "live" : !r.modelData.confirmed ? "wait" : r.modelData.role !== "viewer" ? "good" : "off"
                text: r.modelData.suspended ? "Suspended" : !r.modelData.confirmed ? "Hasn’t confirmed their email" : r.modelData.role === "viewer" ? "Viewer, " + (r.modelData.last_watched ? "watched " + Words.low(Words.ago(r.modelData.last_watched, HubData.now)) : "hasn’t watched yet") : Words.roleName(r.modelData.role) }
        }
    }
}
