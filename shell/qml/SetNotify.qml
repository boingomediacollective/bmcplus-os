import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["noteTime", "noteCorner", "noteSound", "flash", "quietRecording", "quietFull", "quietNight", "quietFrom", "quietTo", "noteApps"]
    readonly property var hours: Array.from({ length: 24 }, (_, i) => ({ id: i, name: Qt.formatTime(new Date(2026, 0, 1, i), Shell.clock24 ? "HH:mm" : "h AP") }))
    readonly property var known: { const all = Object.keys(Shell.noteFrom).concat(Object.keys(Pref.noteApps)).concat(Programs.installed.filter(a => a.main).map(a => a.name)); return all.filter((n, i) => all.indexOf(n) === i).sort() }
    Card { title: "Pop-ups"
        OptSwitch { title: "Do not disturb"; info: "Nothing pops up until you turn it off. Everything still lands in the list."; find: "focus silent"; on: Shell.quietTime; onFlipped: v => Shell.quietTime = v }
        OptSlide { title: "Stay on screen"; info: "Ones with buttons stay a little longer."; key: "noteTime"; from: 2; to: 30; unit: " s" }
        OptChips { title: "Corner"; key: "noteCorner"; options: [{ id: "top", name: "Top right" }, { id: "bottom", name: "Bottom right" }] }
        OptSwitch { title: "Sound"; key: "noteSound" }
        OptSwitch { title: "Flash the screen"; info: "Two soft pulses, for when you can’t hear the sound."; key: "flash" }
        Line { title: "Try it"; Btn { label: "Show one"; onClicked: Shell.notify("bell", "This is a pop-up", "It leaves by itself, or when you click it.") } }
    }
    Card { title: "Quiet by itself"
        OptSwitch { title: "While recording"; key: "quietRecording" }
        OptSwitch { title: "While an app fills the screen"; key: "quietFull" }
        OptSwitch { title: "At night"; key: "quietNight" }
        Line { visible: Pref.quietNight; title: "Night hours"; Row { spacing: 8; Pick { width: 110; label: "Quiet from"; options: p.hours; value: Pref.quietFrom; onPicked: id => Pref.quietFrom = id } T { text: "to"; quiet: true; anchors.verticalCenter: parent.verticalCenter } Pick { width: 110; label: "Quiet until"; options: p.hours; value: Pref.quietTo; onPicked: id => Pref.quietTo = id } } }
    }
    Card { title: "Apps"
        Tell { visible: p.known.length === 0; text: "Apps you install show up here." }
        Repeater { model: p.known
            OptPick { required property string modelData; title: modelData; value: Pref.noteApps[modelData] ?? "all"; options: [{ id: "all", name: "Pop-ups and sound" }, { id: "quiet", name: "Pop-ups only" }, { id: "list", name: "Only in the list" }, { id: "off", name: "Off" }]
                onPicked: id => { const m = Object.assign({}, Pref.noteApps); if (id === "all") delete m[modelData]; else m[modelData] = id; Pref.noteApps = m } } }
    }
}
