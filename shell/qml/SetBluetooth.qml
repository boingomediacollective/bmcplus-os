import QtQuick
import BMC.System
Column {
    id: p
    property string opened
    readonly property var glyphs: ({ sound: "headphones", keyboard: "keyboard", mouse: "mouse", game: "game", phone: "phone", desktop: "laptop", printer: "printer", bluetooth: "bluetooth" })
    Component.onCompleted: { Blue.refresh(); Blue.look(true) }
    Component.onDestruction: Blue.look(false)
    Connections { target: Blue; property bool was: Blue.on; function onChanged() { if (Blue.on && !was) Blue.look(true); was = Blue.on } }
    Rectangle {
        width: parent.width; height: 92; radius: Theme.r(12); color: Theme.fill
        Rectangle { x: 18; width: 48; height: 48; radius: 12; color: Blue.on ? Theme.on : Theme.fill2; anchors.verticalCenter: parent.verticalCenter; Glyph { name: "bluetooth"; size: 26; color: Blue.on ? Theme.pickInk : Theme.ink; anchors.centerIn: parent } }
        Column { x: 82; width: parent.width - 170; anchors.verticalCenter: parent.verticalCenter; spacing: 2
            T { text: "Bluetooth"; font.pixelSize: 17; font.weight: Font.DemiBold }
            T { quiet: true; width: parent.width; elide: Text.ElideRight; text: !Blue.available ? "No Bluetooth found on this laptop." : Blue.on ? "On. This laptop is called " + Blue.name + "." : "Off" } }
        Switch { visible: Blue.available; label: "Bluetooth"; on: Blue.on; onFlipped: v => Blue.setOn(v); anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter } }
    }
    // What the other device wants to know while pairing
    Rectangle {
        id: q
        visible: !!Blue.question.kind; width: parent.width; height: qc.implicitHeight + 36; radius: Theme.r(12); color: Theme.fill2; border.width: 2; border.color: Theme.on
        onVisibleChanged: if (visible) Blue.question.kind === "type" ? code.forceActiveFocus() : yes_.forceActiveFocus()
        Column { id: qc; x: 18; y: 18; width: parent.width - 36; spacing: 10
            T { width: parent.width; wrapMode: Text.WordWrap; font.weight: Font.DemiBold; Accessible.role: Accessible.AlertMessage
                text: ({ same: Blue.question.code ? "Does " + Blue.question.name + " show this number?" : "Let " + Blue.question.name + " connect?", type: "Type the code from " + Blue.question.name, show: "Type this on " + Blue.question.name + ", then press Enter there" })[Blue.question.kind] ?? "" }
            T { visible: !!Blue.question.code; text: Blue.question.code ?? ""; font.pixelSize: 30; font.weight: Font.DemiBold; font.letterSpacing: 4 }
            Row { spacing: 8; Field { id: code; visible: Blue.question.kind === "type"; label: "Pairing code"; hint: "Code"; width: 160; height: 36; big: 14; onAccepted: { Blue.answer(true, text); text = "" } }
                Btn { height: 36; label: Blue.question.kind === "show" ? "Stop" : "No"; onClicked: Blue.answer(false) } Btn { id: yes_; visible: Blue.question.kind !== "show"; height: 36; main: true; label: Blue.question.kind === "type" ? "Pair" : "Yes"; onClicked: { Blue.answer(true, code.text); code.text = "" } } }
        }
    }
    Tell { visible: Blue.problem !== ""; text: Blue.problem; color: Theme.error }
    Card { visible: Blue.on && Blue.known.length > 0; title: "Your devices"
        Repeater { model: Blue.known
            Column { id: k; required property var modelData; width: parent.width
                Line { title: k.modelData.name; info: Blue.busy === k.modelData.path ? "Connecting…" : (k.modelData.connected ? "Connected" : "Not connected") + (k.modelData.battery >= 0 ? ", battery " + k.modelData.battery + "%" : "")
                    Row { spacing: 8
                        Glyph { name: p.glyphs[k.modelData.kind] ?? "bluetooth"; size: 19; color: Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
                        Btn { label: k.modelData.connected ? "Disconnect" : "Connect"; enabled: !Blue.busy; onClicked: k.modelData.connected ? Blue.disconnectFrom(k.modelData.path) : Blue.connectTo(k.modelData.path) }
                        Btn { icon: "more"; label: ""; Accessible.name: "More for " + k.modelData.name; onClicked: p.opened = p.opened === k.modelData.path ? "" : k.modelData.path } } }
                Row { visible: p.opened === k.modelData.path; spacing: 8; bottomPadding: 14
                    Field { id: nn; label: "New name"; hint: "New name"; width: 200; height: 34; big: 14; onAccepted: { Blue.rename(k.modelData.path, text); p.opened = "" } }
                    Btn { label: "Rename"; height: 34; enabled: nn.text.trim() !== ""; onClicked: { Blue.rename(k.modelData.path, nn.text); p.opened = "" } }
                    Btn { label: "Forget"; height: 34; onClicked: Blue.forget(k.modelData.path) } } } }
    }
    Card { visible: Blue.on; title: Blue.looking ? "Nearby, still looking…" : "Nearby"; info: "Put the other device in pairing mode. Headphones often want the button held for a few seconds."
        Tell { visible: Blue.nearby.length === 0; text: Blue.looking ? "Nothing found yet." : "Not looking right now." }
        Repeater { model: Blue.nearby
            Line { id: n; required property var modelData; title: modelData.name; info: Blue.busy === modelData.path ? "Pairing…" : ""
                Row { spacing: 10; Glyph { name: p.glyphs[n.modelData.kind] ?? "bluetooth"; size: 19; color: Theme.quiet; anchors.verticalCenter: parent.verticalCenter } Btn { label: "Pair"; enabled: !Blue.busy; onClicked: Blue.pair(n.modelData.path) } } } }
        Line { visible: !Blue.looking; title: "Look again"; Btn { label: "Look"; onClicked: Blue.look(true) } }
    }
    Card { visible: Blue.on; title: "This laptop"
        OptSwitch { title: "Others can find this laptop"; info: "Turn it on to send something here from a phone, then off again."; find: "discoverable visible"; on: Blue.visible; onFlipped: v => Blue.setVisible(v) }
        Line { title: "Bluetooth name"; Row { spacing: 8; Field { id: bn; label: "Bluetooth name"; text: Blue.name; width: 200; height: 34; big: 14; onAccepted: Blue.setName(text) } Btn { label: "Save"; height: 34; enabled: bn.text.trim() !== Blue.name; onClicked: Blue.setName(bn.text) } } }
    }
}
