import QtQuick
import BMC.System
import "hub.js" as Words
import "laptops.js" as Lap
// The founders' own laptops. A lost one is locked or erased from here.
HubPageBody {
    id: p
    property var app
    readonly property var list: HubData.laptops ?? []
    Component.onCompleted: { HubData.loadLaptops(); HubData.loadHealth() }
    Timer { interval: 10000; repeat: true; running: p.visible; onTriggered: HubData.loadLaptops() }
    Timer { interval: 60000; repeat: true; running: p.visible; onTriggered: HubData.loadHealth() }
    HubHead { title: "Laptops" }
    T { quiet: true; width: Math.min(parent.width, 640); wrapMode: Text.WordWrap; text: "Lost one? Lock it first. If it isn’t coming back, erase it. While a laptop is off, its files are encrypted and need the startup password." }
    T { visible: HubData.laptopsProblem !== ""; width: parent.width; wrapMode: Text.WordWrap; color: Theme.error; text: "The laptops can’t be shown right now. " + HubData.laptopsProblem }
    T { visible: !p.list.length && !HubData.laptopsProblem; quiet: true; text: HubData.laptops ? "None yet. A laptop appears here when bmcOS is installed on it and a founder signs in." : "Getting the laptops…" }
    T { visible: HubData.healthProblem !== "" && p.list.length > 0; width: Math.min(parent.width, 640); wrapMode: Text.WordWrap; quiet: true; text: HubData.healthProblem }
    Repeater {
        model: p.list
        Rectangle {
            id: l
            required property var modelData
            readonly property bool here: modelData.id === Lost.id
            readonly property var how: Lap.status(modelData, HubData.now, t => Words.low(Words.ago(t, HubData.now)))
            width: parent.width; height: body.implicitHeight + 36; radius: 12; color: Theme.fill
            Glyph { name: l.modelData.kind === "usb" ? "usb" : "laptop"; size: 26; x: 20; y: 20 }
            Column {
                id: body
                x: 64; y: 18; width: parent.width - 84; spacing: 6
                Item { width: parent.width; height: 24
                    T { text: l.modelData.name + (l.here ? " (this one)" : ""); font.pixelSize: 17; font.weight: Font.DemiBold; width: parent.width - dot.width - 16; elide: Text.ElideRight }
                    HubDot { id: dot; width: Math.min(implicitWidth, parent.width * .5); anchors { right: parent.right; verticalCenter: parent.verticalCenter } tone: l.how.tone; text: l.how.text } }
                T { visible: text; quiet: true; width: parent.width; elide: Text.ElideRight; text: [l.modelData.model, l.modelData.version ? "bmcOS " + l.modelData.version : ""].filter(x => x).join(", ") }
                T { visible: text; width: Math.min(parent.width, 640); wrapMode: Text.WordWrap; text: l.how.about }
                T { visible: l.modelData.state === "lock" && l.modelData.message; quiet: true; width: Math.min(parent.width, 640); wrapMode: Text.WordWrap; text: "Its screen says: " + l.modelData.message }
                HubHealth { laptop: l.modelData }
                Flow { width: parent.width; spacing: 8; topPadding: 6
                    Repeater { model: Lap.choices(l.modelData, l.here); Btn { required property string modelData; label: Lap.button(modelData, l.modelData); onClicked: p.app.edit("laptop", l.modelData, modelData) } } }
            }
        }
    }
}
