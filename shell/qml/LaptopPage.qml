import QtQuick
import BMC.System
// Settings for the place bmcOS saves to, this laptop or this USB: how it opens, and ways back when something goes wrong.
Column {
    id: p
    property var info: ({})
    readonly property bool usb: Laptop.mode === "stick"
    readonly property string what: usb ? "USB" : "laptop"
    property string open          // password, code or nothing
    property string problem
    property string done
    property string code
    property bool busy: false
    Component.onCompleted: Laptop.ask("look")
    function go(name, args) { problem = ""; done = ""; busy = true; Laptop.ask(name, args ?? {}) }
    function show(what) { problem = ""; done = ""; code = ""; open = open === what ? "" : what; if (open) (open === "code" ? pw : old).forceActiveFocus() }
    function change() {
        if (busy) return
        if (fresh.text !== again.text) { problem = "The two new passwords aren’t the same."; return }
        go("password", { password: old.text, "new": fresh.text })
        old.text = fresh.text = again.text = ""
    }
    function newCode() { if (!busy) { go("code", { password: pw.text }); pw.text = "" } }
    Connections {
        target: Laptop
        function onAnswered(name, r) {
            if (name === "look") { p.info = r; return }
            p.busy = false
            if (r.problem) { p.problem = r.problem; Audio.play("error"); return }
            if (name === "password") { p.open = ""; p.done = "Your " + p.what + " password is changed." }
            else if (name === "code") { p.open = ""; p.code = r.code }
            else if (name === "back" || name === "recovery") Sys.restart()
        }
    }
    Card {
        visible: !Laptop.kept
        Line {
            title: p.info.saved === "closed" ? "This USB has saved files" : "Save on this USB"
            info: p.info.saved === "closed" ? "You started fresh, so nothing is saved now. Restart and pick “Run bmcOS from this USB” to use them." : p.info.room === false ? "This USB is too small to save on. It needs 16 GB or more." : "Nothing is saved right now. Your files, apps and settings can stay on this USB, locked with a password."
            Btn { visible: p.info.room !== false && p.info.saved !== "other"; label: p.info.saved === "closed" ? "Start over" : "Set it up"; onClicked: { Shell.saveAsked = true; Shell.stage = "laptop" } }
        }
    }
    Card {
        visible: Laptop.kept
        Line { title: "Encryption"; info: "Everything you save is locked with your " + p.what + " password."; T { text: "On"; color: Theme.good; font.weight: Font.Medium } }
        Line { title: p.usb ? "USB password" : "Laptop password"; info: p.usb ? "The one you type when you start from this USB." : "The one you type when the laptop turns on."; Btn { label: "Change"; onClicked: p.show("password") } }
        Column {
            visible: p.open === "password"; width: parent.width; spacing: 8; bottomPadding: 16
            Field { id: old; label: "Password now, or recovery code"; hint: label; secret: true; width: Math.min(380, parent.width) }
            Field { id: fresh; label: "New password"; hint: label; secret: true; width: old.width }
            Field { id: again; label: "New password again"; hint: label; secret: true; width: old.width; onAccepted: p.change() }
            Btn { main: true; enabled: !p.busy; label: p.busy ? "Changing" : "Change password"; onClicked: p.change() }
        }
        Line { title: "Recovery code"; info: "Opens the " + p.what + " if you forget the password. A new one replaces the old one."; Btn { label: "New code"; onClicked: p.show("code") } }
        Column {
            visible: p.open === "code"; width: parent.width; spacing: 8; bottomPadding: 16
            Field { id: pw; label: p.usb ? "USB password" : "Laptop password"; hint: label; secret: true; width: Math.min(380, parent.width); onAccepted: p.newCode() }
            Btn { main: true; enabled: !p.busy; label: p.busy ? "Making it" : "Make a new code"; onClicked: p.newCode() }
        }
        Column {
            visible: p.code !== ""; width: parent.width; bottomPadding: 16
            CodeCard { width: Math.min(440, parent.width); code: p.code }
            T { topPadding: 8; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "Take a photo of it or write it down, and keep it away from this " + p.what + ". It won’t be shown again." }
        }
        T { visible: text !== ""; text: p.problem || p.done; color: p.problem ? Theme.error : Theme.good; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap; bottomPadding: 12; Accessible.role: Accessible.AlertMessage }
        Line { title: "Previous version"; info: p.info.previous ? "Goes back to bmcOS " + p.info.previous + ". Your files stay. The laptop restarts." : "There’s none yet. It appears after your first update."; Btn { visible: !!p.info.previous; enabled: !p.busy; label: "Go back and restart"; onClicked: p.go("back") } }
        Line { visible: !p.usb; title: "Recovery screen"; info: "Repair bmcOS, or erase this laptop. Restarts the laptop."; Btn { enabled: !p.busy; label: "Restart to recovery"; onClicked: p.go("recovery") } }
    }
}
