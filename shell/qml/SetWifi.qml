import QtQuick
import BMC.System
Column {
    id: p
    property string opened
    readonly property var d: Links.details
    readonly property var now: Links.saved.find(s => s.now)
    readonly property bool home: typeof Guard !== "undefined"
    Component.onCompleted: { Links.refresh(); Net.refresh(true) }
    Component.onDestruction: Links.close()
    function show(id) { opened = opened === id ? "" : id; opened ? Links.open(id) : Links.close() }
    Rectangle {
        width: parent.width; height: 92; radius: Theme.r(12); color: Theme.fill
        Rectangle { x: 18; width: 48; height: 48; radius: 12; color: Net.current ? Theme.on : Theme.fill2; anchors.verticalCenter: parent.verticalCenter; Glyph { name: Net.on ? "wifi" : "wifi-off"; size: 26; color: Net.current ? Theme.pickInk : Theme.ink; anchors.centerIn: parent } }
        Column { x: 82; width: parent.width - 170; anchors.verticalCenter: parent.verticalCenter; spacing: 2
            T { text: "Wi-Fi"; font.pixelSize: 17; font.weight: Font.DemiBold }
            T { quiet: true; width: parent.width; elide: Text.ElideRight; text: !Net.available ? "No Wi-Fi adapter found on this laptop." : !Net.on ? "Off" : Net.current ? "Connected to " + Net.current : Net.wired ? "Not in use. This laptop is connected by cable." : "Not connected" } }
        Switch { visible: Net.available; label: "Wi-Fi"; on: Net.on; onFlipped: v => { Net.setOn(v); Links.refresh() } anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter } }
    }
    component Net_: Line { id: n; property var net; title: net.name ?? ""; info: net.now ? "Connected" : ""
        Row { spacing: 8; Btn { label: p.opened === n.net.id ? "Close" : "Details"; Accessible.name: label + " for " + n.net.name; onClicked: p.show(n.net.id) } } }
    Card { visible: Net.on && !!p.now; title: "This network"
        Net_ { visible: !!p.now; net: p.now ?? ({}) }
        Loader { width: parent.width; active: p.opened !== "" && p.opened === p.now?.id; visible: active; sourceComponent: details }
    }
    Card { visible: Net.available && Net.on; title: "Other networks"; find: "join connect"
        Item { width: 1; height: 8 }
        WifiList { width: parent.width; most: 14 }
        Line { id: hid; property bool open: false; title: "A hidden network"; info: "One that doesn’t show its name."; Btn { label: hid.open ? "Close" : "Join"; onClicked: hid.open = !hid.open } }
        Row { visible: hid.open; spacing: 8; bottomPadding: 14
            Field { id: hn; label: "Network name"; hint: "Network name"; width: 200; height: 36; big: 14 }
            Field { id: hp; label: "Wi-Fi password"; hint: "Password"; secret: true; width: 180; height: 36; big: 14; onAccepted: jh.clicked() }
            Btn { id: jh; label: "Join"; main: true; height: 36; enabled: hn.text !== "" && !Links.busy; onClicked: Links.joinHidden(hn.text, hp.text) } }
        Tell { visible: Links.problem !== ""; text: Links.problem; color: Theme.error }
    }
    Card { visible: others.count > 0; title: "Networks this laptop knows"; find: "saved forget remembered"
        Repeater { id: others; model: Links.saved.filter(s => !s.now)
            Column { id: o; required property var modelData; width: parent.width
                Net_ { net: o.modelData }
                Loader { width: parent.width; active: p.opened === o.modelData.id; visible: active; sourceComponent: details } } }
    }
    Component { id: details; Column {
        width: parent?.width ?? 0; bottomPadding: 10; leftPadding: 0
        Fact { visible: !!p.d.signal; title: "Signal"; value: p.d.signal + "%, " + (p.d.band ?? "") + (p.d.rate ? ", " + p.d.rate : "") }
        Fact { visible: !!p.d.lock; title: "Safety"; value: p.d.lock ?? "" }
        Fact { visible: !!p.d.address; title: "Address"; value: p.d.address ?? "" }
        Fact { visible: !!p.d.gateway; title: "Router"; value: p.d.gateway ?? "" }
        Fact { visible: !!p.d.dns; title: "DNS"; value: p.d.dns ?? "" }
        Fact { visible: !!p.d.hardware; title: "This laptop’s hardware address"; value: p.d.hardware ?? "" }
        Loader { width: parent.width; active: p.home && p.d.now === true; visible: active; sourceComponent: OptSwitch { title: "This is my home network"; info: "Printers and phones here can find this laptop. Keep it off anywhere else."; on: Guard.home; onFlipped: v => Guard.setHome(v) } }
        OptSwitch { title: "Join by itself"; on: p.d.auto ?? true; onFlipped: v => Links.setAuto(p.d.id, v) }
        OptSwitch { title: "Go easy on data"; info: "For a phone’s hotspot or a plan with a limit. Apps that ask will hold back big downloads."; on: p.d.metered ?? false; onFlipped: v => Links.setMetered(p.d.id, v) }
        OptPick { visible: p.d.wifi ?? false; title: "Private address"; info: "Hides which laptop this is from the network."; value: p.d.mac || "default"; hint: "Automatic"; options: [{ id: "stable-ssid", name: "One for this network" }, { id: "random", name: "New each time" }, { id: "permanent", name: "The real one" }]; onPicked: id => Links.setPrivate(p.d.id, id) }
        Line { title: "Own DNS"; info: "Empty uses what the network says."; Row { spacing: 8; Field { id: dn; label: "DNS servers"; hint: "1.1.1.1, 8.8.8.8"; text: p.d.ownDns ?? ""; width: 200; height: 34; big: 14; onAccepted: Links.setDns(p.d.id, text) } Btn { label: "Save"; height: 34; onClicked: Links.setDns(p.d.id, dn.text) } } }
        Line { title: "Own address"; info: "Empty is automatic."; Row { spacing: 8; Field { id: ad; label: "Address"; hint: "192.168.1.20/24"; text: p.d.ownAddress ?? ""; width: 150; height: 34; big: 14 } Field { id: gw; label: "Router address"; hint: "Router"; text: p.d.ownGateway ?? ""; width: 120; height: 34; big: 14 } Btn { label: "Save"; height: 34; onClicked: Links.setAddress(p.d.id, ad.text.trim(), gw.text.trim()) } } }
        Line { title: "Leave"; Row { spacing: 8; Btn { visible: p.d.now === true; label: "Disconnect"; onClicked: Links.disconnect(p.d.id) } Btn { label: "Forget"; onClicked: { p.opened = ""; Links.forget(p.d.id) } } } }
    } }
}
