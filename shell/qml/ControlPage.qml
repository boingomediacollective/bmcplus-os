import QtQuick
import BMC.System
// What opens behind a control: networks, Bluetooth things, where sound goes, power.
Column {
    id: g
    property string page
    signal back()
    readonly property var titles: ({ wifi: "Wi-Fi", bluetooth: "Bluetooth", sound: "Sound", power: "Power" })
    readonly property var settings: ({ wifi: "wifi", bluetooth: "bluetooth", sound: "sound", power: "power" })
    spacing: 10
    onPageChanged: { if (page === "wifi") { Net.clearProblem(); Net.refresh(true) } if (page === "bluetooth") { Blue.refresh(); if (Blue.on) Blue.look(true) } else if (Blue.looking) Blue.look(false); Mixer.watching = page === "sound" }
    Component.onDestruction: Mixer.watching = false
    Item {
        width: parent.width; height: 30
        Press { id: b; width: 30; height: 30; radius: 15; label: "Back"; onClicked: g.back(); Rectangle { anchors.fill: parent; radius: 15; color: b.hovered ? Theme.fill2 : Theme.fill } Glyph { name: "back"; size: 16; anchors.centerIn: parent } }
        T { x: 42; text: g.titles[g.page] ?? ""; font.pixelSize: 17; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        Switch { visible: g.page === "wifi" && Net.available; label: "Wi-Fi"; on: Net.on; onFlipped: v => Net.setOn(v); anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
        Switch { visible: g.page === "bluetooth" && Blue.available; label: "Bluetooth"; on: Blue.on; onFlipped: v => Blue.setOn(v); anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
    }
    component Pick: Press {
        id: k
        property string icon; property string name; property string side; property bool on: false
        width: g.width; height: 38; radius: 9; ringInside: true; label: name + (on ? ", in use" : "")
        Rectangle { anchors.fill: parent; radius: 9; color: k.hovered ? Theme.fill2 : "transparent" }
        Glyph { name: k.on ? "check" : k.icon; size: 17; x: 9; anchors.verticalCenter: parent.verticalCenter }
        T { x: 38; width: parent.width - 48 - s.width - 8; text: k.name; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
        T { id: s; text: k.side; quiet: true; font.pixelSize: 13; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } }
    }
    T { visible: g.page === "wifi" && Net.wired; quiet: true; text: "Connected by cable." }
    Loader { width: parent.width; active: g.page === "wifi" && Net.available; visible: active; sourceComponent: WifiList {} }
    Column {
        visible: g.page === "bluetooth"; width: parent.width
        T { visible: !Blue.on; quiet: true; text: "Turn it on to use headphones, mice and phones."; width: parent.width; wrapMode: Text.WordWrap }
        Repeater {
            model: Blue.on ? Blue.known : []
            Pick { required property var modelData; icon: "bluetooth"; name: modelData.name; on: modelData.connected; side: Blue.busy === modelData.path ? "Working…" : modelData.connected ? (modelData.battery > 0 ? modelData.battery + "%" : "Connected") : ""; onClicked: modelData.connected ? Blue.disconnectFrom(modelData.path) : Blue.connectTo(modelData.path) }
        }
        T { visible: Blue.on && Blue.known.length === 0; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "Nothing is connected yet. Add something in Settings." }
        T { visible: Blue.problem !== ""; text: Blue.problem; color: Theme.error; width: parent.width; wrapMode: Text.WordWrap }
    }
    Column {
        visible: g.page === "sound"; width: parent.width
        T { text: "Play through"; quiet: true; font.pixelSize: 13; bottomPadding: 4 }
        Repeater { model: Mixer.outputs; Pick { required property var modelData; icon: modelData.kind; name: modelData.name; on: modelData.now; onClicked: Mixer.use(modelData.id) } }
        T { visible: Mixer.outputs.length === 0; quiet: true; text: "No speakers or headphones found." }
        T { visible: Mixer.inputs.length > 0; text: "Microphone"; quiet: true; font.pixelSize: 13; topPadding: 10; bottomPadding: 4 }
        Repeater { model: Mixer.inputs; Pick { required property var modelData; icon: "mic"; name: modelData.name; on: modelData.now; side: modelData.muted ? "Muted" : ""; onClicked: Mixer.use(modelData.id) } }
        T { visible: apps.count > 0; text: "Apps"; quiet: true; font.pixelSize: 13; topPadding: 10; bottomPadding: 4 }
        Repeater {
            id: apps
            model: Mixer.apps.filter(a => !a.records)
            Item { required property var modelData; width: g.width; height: 40
                T { x: 9; width: 110; text: parent.modelData.name; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                Slide { x: 128; width: parent.width - 138; label: parent.modelData.name; value: parent.modelData.volume; anchors.verticalCenter: parent.verticalCenter; onMoved: v => Mixer.setVolume(parent.modelData.id, v) } }
        }
    }
    Column {
        visible: g.page === "power"; width: parent.width
        Repeater { model: Tiles.modeOrder; Pick { required property string modelData; icon: "bolt"; name: Tiles.modes[modelData]; on: Sys.mode === modelData; onClicked: Sys.mode = modelData } }
        T { width: parent.width; wrapMode: Text.WordWrap; quiet: true; topPadding: 6; text: Shell.powerWords[Sys.mode] ?? "" }
    }
    Btn { label: "Open Settings"; onClicked: Shell.open("settings", g.settings[g.page]) }
}
