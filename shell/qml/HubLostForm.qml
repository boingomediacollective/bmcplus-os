import QtQuick
import BMC.System
import "laptops.js" as Laptops
// Locking, unlocking, erasing, renaming or removing one laptop. BMC+ checks every step again.
HubSheet {
    id: f
    property var app
    property var row
    property string what               // lock, unlock, erase, name or forget
    property string ticket             // from the first confirmation of an erase
    readonly property bool asks: what === "unlock" || what === "forget" || (what === "erase" && !ticket)
    readonly property bool off: what === "unlock" && row.state === "erase"
    title: what === "lock" ? "Lock " + row.name : off ? "Call off the erase?" : what === "unlock" ? "Unlock " + row.name : what === "name" ? "Rename " + row.name : what === "forget" ? "Take " + row.name + " off the list" : ticket ? "Last step" : "Erase " + row.name + "?"
    yes: what === "lock" ? "Lock it" : off ? "Call it off" : what === "unlock" ? "Unlock" : what === "name" ? "Save" : what === "forget" ? "Take it off" : ticket ? "Erase for good" : "Continue"
    fits: what === "name" ? name.text.trim() !== "" : what === "lock" ? true : asks ? pass.text !== "" : Laptops.isName(name.text, row.name)
    function done(bad, words) { if (bad) { fail(bad); return } busy = false; HubData.loadLaptops(); HubData.said(words, false, null); closed() }
    function rpc(question, args, words) { HubData.ask("POST", "rest/v1/rpc/" + question, Object.assign({ laptop: row.id }, args), bad => done(bad, words)) }
    function sure(question, args, then) {
        Lost.sure(Session.email, pass.text, question, JSON.stringify(Object.assign({ laptop: row.id }, args)), (bad, answer) => { if (bad) { pass.text = ""; fail(bad) } else then(answer) })
    }
    property string typed              // the password from the first step, for the second
    component Say: T { width: parent.width; wrapMode: Text.WordWrap }

    Say { visible: f.what === "lock"; text: "No PIN or password opens it anymore, and it signs out of BMC+. A founder can unlock it with their BMC+ password, here or on the laptop." }
    HubWell { id: message; visible: f.what === "lock"; label: "What its screen says"; lines: 3; most: 200; text: f.row.message || "If you found it, please contact support@bmcplus.tv." ; info: "Anyone holding the laptop can read this." }

    Say { visible: f.off; text: "It hasn’t started yet, so nothing is gone. The laptop opens as usual again." }
    Say { visible: f.what === "unlock" && !f.off; text: "It asks for its usual PIN or password again. Only do this when you know who has it." }
    Say { visible: f.what === "forget"; text: "It joins again by itself when a founder signs in on it." }

    Say { visible: f.what === "erase" && !f.ticket; text: "Every file, app and setting on it is gone for good. The recovery code won’t bring anything back." }
    Say { visible: f.what === "erase" && !f.ticket; quiet: true; text: "Files on the shared drive and backups on other laptops stay. If it’s off or offline, it erases when it’s next on and online." }
    Say { visible: f.ticket !== ""; text: "Type " + f.row.name + " to erase it. Once it starts, nobody can stop it." }

    HubWell { id: name; visible: f.what === "name" || f.ticket !== ""; label: f.what === "name" ? "Name" : "The laptop’s name"; most: 40; text: f.what === "name" ? f.row.name : ""; hint: f.what === "name" ? "" : f.row.name; onAccepted: if (f.fits && !f.busy) f.go() }
    HubWell { id: pass; visible: f.asks; label: "Your BMC+ password"; secret: true; most: 128; info: "For " + Session.email; onAccepted: if (f.fits && !f.busy) f.go() }

    onGo: {
        problem = ""; busy = true
        if (what === "lock") rpc("os_laptop_lock", { new_message: message.text }, row.state === "lock" ? "The message is changed." : row.name + " locks as soon as it’s online.")
        else if (what === "name") rpc("os_laptop_rename", { new_name: name.text }, "Renamed.")
        else if (what === "unlock") sure("os_laptop_release", {}, () => { if (row.id === Lost.id) Lost.look(); done("", off ? "The erase is called off." : row.name + " is unlocked.") })
        else if (what === "forget") sure("os_laptop_forget", {}, () => done("", row.name + " is off the list."))
        else if (!ticket) sure("os_laptop_erase_ask", {}, answer => { busy = false; typed = pass.text; pass.text = ""; ticket = JSON.parse(answer); name.box.forceActiveFocus() })
        else Lost.sure(Session.email, typed, "os_laptop_erase", JSON.stringify({ laptop: row.id, ticket: ticket, typed_name: name.text }), bad => done(bad, row.name + " erases as soon as it’s online."))
    }
    Component.onCompleted: Qt.callLater(() => { const w = what === "lock" ? message : what === "name" ? name : pass; if (w.box) w.box.forceActiveFocus() })
}
