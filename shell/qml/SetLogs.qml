import QtQuick
import BMC.System
Column {
    id: p
    property string level: "err"
    property string from: "all"
    property string say
    function read() { Machine.readLogs(level, from === "bmc" ? "bmc-shell" : "", from === "kernel") }
    Component.onCompleted: read()
    Card { title: "What to show"; info: "Since bmcOS started. Newest first."
        OptChips { title: "How serious"; options: [{ id: "err", name: "Errors" }, { id: "warning", name: "Warnings too" }, { id: "all", name: "Everything" }]; value: p.level; onPicked: id => { p.level = id; p.read() } }
        OptChips { title: "From"; options: [{ id: "all", name: "Everything" }, { id: "bmc", name: "The desktop" }, { id: "kernel", name: "The kernel" }]; value: p.from; onPicked: id => { p.from = id; p.read() } }
        Line { title: "Save them"; info: p.say || "One file in Documents, to send to someone who helps. Look through it first."; Row { spacing: 8; Btn { label: "Read again"; onClicked: p.read() } Btn { label: "Save"; onClicked: { const f = Machine.saveLogs(); p.say = f ? "Saved as " + f.split("/").pop() + "." : "It couldn’t be saved." } } } }
    }
    Card { title: Machine.logs.length + " lines"
        Tell { visible: Machine.logs.length === 0; text: "Nothing to show. That’s good." }
        Repeater { model: Machine.logs.slice(0, 150)
            Column { required property var modelData; width: parent.width; topPadding: 9; bottomPadding: 9; spacing: 2
                Row { spacing: 8; T { text: Qt.formatTime(new Date(modelData.at), "HH:mm:ss"); quiet: true; font.pixelSize: 12 } T { text: modelData.who; font.pixelSize: 12; font.weight: Font.DemiBold; color: modelData.level <= 3 ? Theme.error : Theme.ink } }
                T { text: modelData.text; width: parent.width; wrapMode: Text.WrapAnywhere; font.family: "Geist Mono"; font.pixelSize: 12; maximumLineCount: 6; elide: Text.ElideRight; textFormat: Text.PlainText } } }
    }
}
