import QtQuick
import BMC.System
Column {
    id: p
    property var host
    property string say
    Component.onCompleted: { Links.refresh(); Machine.refresh() }
    Card { title: "Connections"
        Tell { visible: Links.wires.length === 0; text: "No network card found." }
        Repeater { model: Links.wires; Fact { required property var modelData; title: modelData.kind === "wifi" ? "Wi-Fi" : "Cable"; info: modelData.name; value: modelData.on ? "Connected" + (modelData.label ? " to " + modelData.label : "") : modelData.state === "unavailable" ? (modelData.kind === "wifi" ? "Off" : "No cable") : "Not connected"; tone: modelData.on ? Theme.good : Theme.quiet } }
        OptSwitch { title: "Flight mode"; info: "Turns off Wi-Fi and every other radio NetworkManager runs. Bluetooth has its own switch."; find: "airplane radio"; on: Links.flight; onFlipped: v => { Links.setFlight(v); Net.refresh() } }
        Line { title: "Wi-Fi networks"; Btn { label: "Open Wi-Fi"; onClicked: Shell.settingsPage = "wifi" } }
    }
    Card { title: "Share this connection"
        OptSwitch { title: "Hotspot"; info: Links.hotspot ? "Other devices can join “bmcOS” with this password: " + (Links.hotspotKey || "the one you were given") : "Turns this laptop into a Wi-Fi network. It leaves the Wi-Fi it’s on, so use it with a cable."; find: "tethering share internet"; on: Links.hotspot; can: Net.available && !Links.busy; onFlipped: v => Links.setHotspot(v) }
    }
    Card { title: "VPN"; info: "WireGuard works here. Your VPN service gives you a .conf file for it."
        Repeater { model: Links.vpns; Line { id: v; required property var modelData; title: modelData.name; info: modelData.now ? "On" : ""; Row { spacing: 10; Btn { label: "Remove"; onClicked: Links.forget(v.modelData.id) } Switch { label: v.title; on: v.modelData.now; onFlipped: x => Links.useVpn(v.modelData.id, x); anchors.verticalCenter: parent.verticalCenter } } } }
        Line { title: "Add a VPN"; find: "wireguard import"; Btn { label: "Choose a file"; onClicked: p.host.chooseFile("Choose a WireGuard file", [".conf"], f => Links.addVpn(f[0])) } }
    }
    Tell { visible: Links.problem !== ""; text: Links.problem; color: Theme.error }
    Card { title: "This laptop on the network"
        Line { title: "Laptop name"; info: p.say || "What routers, printers and other computers call it."; find: "hostname computer name"; Row { spacing: 8; Field { id: hn; label: "Laptop name"; text: Machine.now.host ?? ""; width: 200; height: 34; big: 14; onAccepted: hs.clicked() } Btn { id: hs; label: "Save"; height: 34; enabled: hn.text.trim().toLowerCase() !== Machine.now.host; onClicked: p.say = Machine.choose("host", hn.text.trim().toLowerCase()) } } }
        Line { visible: Desk.hasPage("SetSecurity.qml"); title: "Firewall"; Btn { label: "Open Firewall and defender"; onClicked: Shell.settingsPage = "security" } }
    }
}
