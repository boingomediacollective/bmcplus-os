import QtQuick
import BMC.System
Column {
    id: p
    property string whose: "system"
    property string look
    function read() { Machine.readServices(whose === "mine") }
    Component.onCompleted: { read(); Machine.readStart() }
    Card { title: "The last start"
        Fact { title: "Took"; value: Machine.startTime || "Still counting…" }
        Repeater { model: Machine.slow.slice(0, 8); Fact { required property var modelData; title: modelData.name; value: modelData.time ?? "" } }
        Line { title: "Apps that open at start"; Btn { label: "Open Apps"; onClicked: Shell.openSetting("apps", "Open when bmcOS starts") } }
    }
    Card { title: "Services"; info: "Parts that work in the background. Only ones that are safe to stop have buttons. After a restart they run again."; find: "systemd daemon"
        OptChips { title: "Whose"; options: [{ id: "system", name: "The system’s" }, { id: "mine", name: "Yours" }]; value: p.whose; onPicked: id => { p.whose = id; p.read() } }
        Line { title: "Find one"; Field { label: "Find a service"; hint: "Name"; width: 220; height: 34; big: 14; onTextChanged: p.look = text.toLowerCase() } }
        Repeater { model: Machine.services.filter(s => (s.name + s.unit).toLowerCase().includes(p.look)).slice(0, 80)
            Line { id: v; required property var modelData; title: modelData.name; info: modelData.unit + ", " + (modelData.state === "active" ? "running" : modelData.state === "failed" ? "failed" : "stopped")
                Row { visible: !!v.modelData.can; spacing: 8; Btn { label: v.modelData.state === "active" ? "Stop" : "Start"; onClicked: Machine.service(v.modelData.unit, v.modelData.state === "active" ? "stop" : "start", p.whose === "mine") } Btn { label: "Restart"; onClicked: Machine.service(v.modelData.unit, "restart", p.whose === "mine") } } } }
    }
}
