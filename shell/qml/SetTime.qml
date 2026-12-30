import QtQuick
import BMC.System
Column {
    id: p
    property string say
    readonly property var resets: ["clock24", "weekMonday", "dateStyle"]
    readonly property bool auto_: (Machine.set.ntp ?? "on") !== "off"
    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: p.now = new Date() }
    Component.onCompleted: Machine.refresh()
    Card { title: "Clock"
        Fact { title: "Now"; value: Qt.formatDateTime(p.now, Shell.clock24 ? "dddd, MMMM d, HH:mm" : "dddd, MMMM d, h:mm AP") }
        OptSwitch { title: "Set the clock by itself"; info: "Asks a time server on the internet."; find: "automatic ntp"; on: p.auto_; onFlipped: v => p.say = Machine.choose("ntp", v ? "on" : "off") }
        Line { visible: !p.auto_; title: "Set it by hand"; Row { spacing: 8
            Field { id: dt; label: "Date and time"; hint: "2026-12-31 18:30"; width: 180; height: 34; big: 14; Component.onCompleted: text = Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm") }
            Btn { label: "Set"; height: 34; enabled: /^\d{4}-\d\d-\d\d \d\d:\d\d$/.test(dt.text); onClicked: Machine.setClock(dt.text) } } }
        OptPick { title: "Time zone"; options: (Machine.zones.includes(Machine.zone) || !Machine.zone ? Machine.zones : [Machine.zone].concat(Machine.zones)).map(z => ({ id: z, name: z.replace(/_/g, " ").replace("/", ", ") })); value: Machine.zone; onPicked: id => p.say = Machine.choose("zone", id) }
        Tell { visible: p.say !== ""; text: p.say; color: Theme.error }
        OptSwitch { title: "24-hour clock"; on: Shell.clock24; onFlipped: v => Shell.clock24 = v }
    }
    Card { title: "Calendar and dates"
        OptSwitch { title: "Weeks start on Monday"; key: "weekMonday" }
        OptChips { title: "Dates look like"; key: "dateStyle"; options: [{ id: "words", name: "Dec 30, 2026" }, { id: "us", name: "12/30/2026" }, { id: "eu", name: "30/12/2026" }, { id: "iso", name: "2026-12-30" }] }
    }
    Card { title: "Language"
        Fact { title: "bmcOS speaks"; value: "English" }
        Line { title: "Type in another language"; Btn { label: "Open Keyboard"; onClicked: Shell.settingsPage = "keyboard" } }
    }
}
