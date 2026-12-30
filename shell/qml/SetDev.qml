import QtQuick
import BMC.System
Column {
    id: p
    property string say
    readonly property var resets: ["fps", "paint", "outlines", "slowMotion", "termSize", "termColors"]
    readonly property bool ssh: (Machine.set.ssh ?? "off") === "on"
    property var keys: Machine.keys()
    Component.onCompleted: Machine.refresh()
    Card { title: "Developer tools"
        OptSwitch { title: "Developer tools"; info: "Adds performance tuning, logs and services to Settings. Everything risky makes an undo point first."; on: Pref.dev; onFlipped: v => { Pref.dev = v; if (!v) { for (const k of ["fps", "paint", "outlines", "slowMotion"]) Pref[k] = false; if (p.ssh) Machine.choose("ssh", "off", "Developer tools off") } } }
    }
    Card { visible: Pref.dev && (Machine.skipped || Machine.undos.length > 0); title: "Undo points"; find: "restore back"
        Tell { visible: Machine.skipped; color: Theme.error; text: "The last start didn’t reach the desktop, so your risky tuning was left out this time. Undo the change that caused it, then restart." }
        Repeater { model: Machine.undos.slice(0, 8); Line { id: u; required property var modelData; required property int index; title: modelData.what; info: "Before this change, " + modelData.at; Btn { label: "Go back to here"; icon: "undo"; onClicked: Machine.undo(u.index) } } }
    }
    Card { visible: Pref.dev; title: "See how the desktop draws"
        OptSwitch { title: "Frames per second"; key: "fps" }
        OptSwitch { title: "Show what gets redrawn"; info: "Colors flash wherever the screen changes."; key: "paint" }
        OptSwitch { title: "Outline every part"; info: "Edges of the buttons, rows and panels in bmcOS."; key: "outlines" }
        OptSwitch { title: "Slow animations"; info: "Five times slower."; key: "slowMotion" }
    }
    Card { visible: Pref.dev; title: "Terminal"
        Line { title: "Terminal"; info: "Ctrl, Alt and T"; Btn { label: "Open"; onClicked: Shell.open("terminal") } }
        OptSlide { title: "Terminal text size"; key: "termSize"; from: 7; to: 24; unit: " pt" }
        OptChips { title: "Terminal colors"; key: "termColors"; options: [{ id: "bmc", name: "bmcOS" }, { id: "black", name: "Black" }, { id: "paper", name: "Paper" }, { id: "matrix", name: "Green" }] }
    }
    Card { visible: Pref.dev; title: "From another computer"; find: "ssh remote"
        OptSwitch { title: "Let another computer sign in"; info: !(Machine.can.ssh ?? false) ? "Isn’t part of this copy of bmcOS." : p.ssh ? "On. From the other computer: ssh founder@" + (Machine.now.host ?? "") + ".local" : "SSH, with keys only. Passwords never work."; on: p.ssh; can: Machine.can.ssh ?? false; onFlipped: v => p.say = Machine.choose("ssh", v ? "on" : "off", "SSH") }
        Repeater { model: p.keys; Line { id: k; required property string modelData; required property int index; title: modelData; Btn { label: "Remove"; onClicked: { Machine.dropKey(k.index); p.keys = Machine.keys() } } } }
        Line { title: "Allow a key"; info: "The .pub line of the other computer."; Row { spacing: 8; Field { id: nk; label: "Public key"; hint: "ssh-ed25519 …"; width: 230; height: 34; big: 14 } Btn { label: "Add"; height: 34; enabled: nk.text.trim() !== ""; onClicked: { p.say = Machine.addKey(nk.text.trim()); if (!p.say) nk.text = ""; p.keys = Machine.keys() } } } }
        Tell { visible: p.say !== ""; text: p.say; color: Theme.error }
    }
}
