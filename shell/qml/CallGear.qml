import QtQuick
import BMC.System
// Which microphone, speaker and camera calls use. Kept for the next call.
Column {
    id: g
    property bool on: false            // showing, so the list is fresh
    default property alias more: rest.data
    readonly property var now: Desk.load("callGear", {}) ?? {}
    property string mic: now.mic ?? ""
    property string speaker: now.speaker ?? ""
    property string camera: now.camera ?? ""
    readonly property var none: ({ id: "", name: "The one bmcOS uses" })
    function list(l) { return [none].concat(l ?? []) }
    function keep() { const c = { mic: mic, speaker: speaker, camera: camera }; Desk.save("callGear", c); Talk.tell("choose", c) }
    onOnChanged: if (on) Talk.tell("devices")
    Timer { interval: 3000; repeat: true; running: g.on; onTriggered: Talk.tell("devices") }   // a phone or headset may come along
    spacing: 16
    T { text: "Microphone and camera"; font.pixelSize: 18; font.weight: Font.DemiBold }
    HubPick { label: "Microphone"; options: g.list(Talk.devices.mics); value: g.mic; onPicked: id => { g.mic = id; g.keep() } }
    HubPick { label: "Speaker"; options: g.list(Talk.devices.speakers); value: g.speaker; onPicked: id => { g.speaker = id; g.keep() } }
    HubPick { label: "Camera"; options: (Talk.devices.cameras ?? []).length ? g.list(Talk.devices.cameras) : [{ id: "", name: "No camera found" }]; value: g.camera; onPicked: id => { g.camera = id; g.keep() }; info: "A phone used as a webcam shows up here too." }
    Column { id: rest; width: parent.width }
}
