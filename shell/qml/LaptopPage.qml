import QtQuick
import BMC.System
// Settings for a laptop that has bmcOS installed: how it opens, and ways back when something goes wrong.
Column {
    id: p
    property var info: ({})
    property string open          // password, code or nothing
    property string problem
    property string done
    property string code
    property bool busy: false
    Component.onCompleted: Laptop.ask("look")
    function go(name, args) { problem = ""; done = ""; busy = true; Laptop.ask(name, args ?? {}) }
    function show(what) { problem = ""; done = ""; code = ""; open = open === what ? "" : what }
    Connections {
        target: Laptop
        function onAnswered(name, r) {
            if (name === "look") { p.info = r; return }
            p.busy = false
            if (r.problem) { p.problem = r.problem; Audio.play("error"); return }
            if (name === "password") { p.open = ""; p.done = "Your laptop password is changed." }
            else if (name === "code") { p.open = ""; p.code = r.code }
            else if (name === "back" || name === "recovery") Sys.restart()
        }
    }
    Line { first: true; title: "Encryption"; info: "Everything you save is locked with your laptop password."; T { text: "On"; color: Theme.good; font.weight: Font.Medium } }
    Line { title: "Laptop password"; info: "The one you type when the laptop turns on."; Btn { label: "Change"; onClicked: p.show("password") } }
    Column {
        visible: p.open === "password"; width: parent.width; spacing: 8; bottomPadding: 16
        Field { id: old; label: "Password now, or recovery code"; hint: label; secret: true; width: Math.min(380, parent.width) }
        Field { id: fresh; label: "New password"; hint: label; secret: true; width: old.width }
        Field { id: again; label: "New password again"; hint: label; secret: true; width: old.width }
        Btn { main: true; enabled: !p.busy; label: p.busy ? "Changing" : "Change password"; onClicked: { if (fresh.text !== again.text) p.problem = "The two new passwords aren’t the same."; else { p.go("password", { password: old.text, "new": fresh.text }); old.text = fresh.text = again.text = "" } } }
    }
    Line { title: "Recovery code"; info: "Opens the laptop if you forget the password. A new one replaces the old one."; Btn { label: "New code"; onClicked: p.show("code") } }
    Column {
        visible: p.open === "code"; width: parent.width; spacing: 8; bottomPadding: 16
        Field { id: pw; label: "Laptop password"; hint: label; secret: true; width: Math.min(380, parent.width) }
        Btn { main: true; enabled: !p.busy; label: p.busy ? "Making it" : "Make a new code"; onClicked: { p.go("code", { password: pw.text }); pw.text = "" } }
    }
    Column {
        visible: p.code !== ""; width: parent.width; bottomPadding: 16
        CodeCard { width: Math.min(440, parent.width); code: p.code }
        T { topPadding: 8; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "Take a photo of it or write it down, and keep it away from this laptop. It won’t be shown again." }
    }
    T { visible: text !== ""; text: p.problem || p.done; color: p.problem ? Theme.error : Theme.good; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap; bottomPadding: 12; Accessible.role: Accessible.AlertMessage }
    Line { title: "Previous version"; info: p.info.previous ? "Goes back to bmcOS " + p.info.previous + ". Your files stay. The laptop restarts." : "There’s none yet. It appears after your first update."; Btn { visible: !!p.info.previous; enabled: !p.busy; label: "Go back and restart"; onClicked: p.go("back") } }
    Line { title: "Recovery screen"; info: "Repair bmcOS, or erase this laptop. Restarts the laptop."; Btn { enabled: !p.busy; label: "Restart to recovery"; onClicked: p.go("recovery") } }
}
