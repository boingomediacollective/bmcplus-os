import QtQuick
import QtQuick.Controls.Basic
import BMC.System
import "hub.js" as Words
import "talk.js" as Say
// Picks something from BMC+ to put in a message: a show, a script or a location.
Rectangle {
    id: c
    property var app
    property string kind
    property string query
    signal picked(var card)
    readonly property var all: kind === "shows" ? HubData.series.map(s => ({ page: "shows", id: s.id, name: s.name ?? "", about: Words.many(HubData.episodes.filter(e => e.series_id === s.id).length, "video") }))
        : kind === "scripts" ? HubData.scripts.map(s => ({ page: "scripts", id: s.id, name: s.title ?? "", about: s.company ?? "" }))
        : HubData.places.map(s => ({ page: "places", id: s.id, name: s.name ?? "", about: s.address ?? "" }))
    readonly property var list: all.filter(x => Words.matches(query, [x.name, x.about]))
    function ask(k) { kind = k; query = ""; q.text = ""; visible = true; q.box.forceActiveFocus() }
    visible: false; anchors.fill: parent; color: Qt.rgba(0, 0, 0, .5); z: 90
    Keys.onEscapePressed: visible = false
    MouseArea { anchors.fill: parent; hoverEnabled: true; onClicked: c.visible = false; onWheel: {} }
    Glass {
        tint: Theme.solid; radius: 16; width: Math.min(460, parent.width - 48); height: Math.min(460, parent.height - 48); anchors.centerIn: parent
        MouseArea { anchors.fill: parent }
        HubWell { id: q; x: 16; y: 16; width: parent.width - 32; hint: ({ shows: "Find a show", scripts: "Find a script", places: "Find a location" })[c.kind] ?? ""; onTyped: c.query = text; onAccepted: if (c.list.length) { c.visible = false; c.picked(c.list[0]) } }
        ListView {
            anchors { fill: parent; topMargin: 66; margins: 10 } clip: true; model: c.visible ? c.list : []; ScrollBar.vertical: ScrollBar {}
            delegate: Press {
                id: r
                required property var modelData
                width: ListView.view.width; height: 50; label: modelData.name; radius: 8; ringInside: true; solid: true; onClicked: { c.visible = false; c.picked(modelData) }
                Rectangle { anchors.fill: parent; radius: 8; color: r.hovered ? Theme.fill2 : "transparent" }
                Glyph { name: Say.CARDS[c.kind]?.icon ?? ""; x: 14; size: 18; anchors.verticalCenter: parent.verticalCenter }
                Column { x: 46; width: parent.width - 58; anchors.verticalCenter: parent.verticalCenter
                    T { text: r.modelData.name; font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
                    T { visible: text; text: r.modelData.about; quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
            }
            T { visible: parent.count === 0; quiet: true; anchors.centerIn: parent; text: "Nothing matches." }
        }
    }
}
