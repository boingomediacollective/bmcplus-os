import QtQuick
import BMC.System
import "hub.js" as Words
// One account: name, what they may do, and shutting them out. The database checks every one of these again.
HubSheet {
    id: f
    property var app
    property var row
    readonly property bool me: row.id === Session.userId
    readonly property bool admin: row.role === "admin"
    title: row.name || row.email; yes: "Save"
    fits: name.text.trim() !== "" || !row.name
    function rpc(fn, args, done) { HubData.ask("POST", "rest/v1/rpc/" + fn, Object.assign({ target: row.id }, args), bad => done(bad)) }
    function once(fn, args, words) { f.closed(); rpc(fn, args, bad => { HubData.said(bad || words, !!bad, null); HubData.loadAccounts() }) }
    component Fact: Item { property string name; property string value; width: parent.width; height: 26; T { text: parent.name; quiet: true } T { text: parent.value; anchors.right: parent.right; width: parent.width - 130; horizontalAlignment: Text.AlignRight; elide: Text.ElideMiddle } }
    Column { width: parent.width
        Fact { name: "Email"; value: f.row.email }
        Fact { name: "Joined"; value: Words.dateText(f.row.joined, HubData.now) }
        Fact { name: "Last sign-in"; value: f.row.last_sign_in ? Words.ago(f.row.last_sign_in, HubData.now) : "Never" }
        Fact { name: "Watched"; value: f.row.watched ? Words.many(f.row.watched, "video") + ", last " + Words.low(Words.ago(f.row.last_watched, HubData.now)) : "Nothing yet" }
        Fact { name: "My List"; value: Words.many(f.row.saved, "title") } }
    HubWell { id: name; label: "Name"; most: 60; text: f.row.name; onTyped: f.dirty = true }
    HubPick { id: role; visible: !f.me; label: "What they may do"; options: Words.ROLES; value: f.row.role; info: (Words.ROLES.find(r => r.id === value) ?? Words.ROLES[0]).about; onPicked: f.dirty = true }
    HubPick { id: scope; visible: !f.me && role.value === "production_manager"; label: "Company they look after"; options: [{ id: "bmc", name: "BMC+" }].concat(HubData.studios.map(s => ({ id: s.id, name: s.name }))); value: f.row.scope || "bmc"; onPicked: f.dirty = true }
    T { visible: f.me; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "This is you, so only your name can change here. Another founder can change the rest." }
    Column { visible: !f.me; width: parent.width; spacing: 8
        T { text: "Access"; font.pixelSize: 13; font.weight: Font.Medium }
        Flow { width: parent.width; spacing: 8
            Btn { label: "Write to them"; onClicked: { const a = f.app, to = f.row.email; f.closed(); a.write(to) } }
            Btn { label: "Email a password reset"; onClicked: { f.closed(); HubData.ask("POST", "auth/v1/recover", { email: f.row.email }, bad => HubData.said(bad || "A reset link is on its way to " + f.row.email + ".", !!bad, null)) } }
            Btn { visible: !f.admin; label: f.row.suspended ? "Let them back in" : "Suspend"; onClicked: f.row.suspended ? f.once("admin_set_suspended", { suspend: false }, "They can sign in again.") : f.app.confirm("Suspend " + f.title + "?", "They are signed out and can’t sign in until you let them back.", "Suspend", () => f.once("admin_set_suspended", { suspend: true }, f.title + " is suspended.")) }
            Btn { visible: !f.admin; label: "Delete account"; icon: "trash"; onClicked: f.app.confirm("Delete " + f.title + "’s account?", "Their list and watch history go too. This can’t be undone.", "Delete", () => f.once("admin_delete_account", {}, "The account is deleted.")) } }
        T { visible: f.admin; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap; text: "To suspend or delete a founder, make them a viewer first." } }
    function save() {
        busy = true
        const steps = []
        if (name.text.trim() !== (row.name ?? "")) steps.push(done => rpc("admin_set_name", { new_name: name.text.trim() }, done))
        if (!me && role.value !== row.role) steps.push(done => rpc("admin_set_role", { new_role: role.value }, done))
        if (!me && role.value === "production_manager" && (scope.value !== row.scope || role.value !== row.role)) steps.push(done => rpc("admin_set_scope", { new_scope: scope.value }, done))
        HubData.chain(steps, bad => { HubData.loadAccounts(); if (bad) { fail(bad); return } HubData.said("Saved.", false, null); closed() })
    }
    onGo: !me && role.value !== row.role && (role.value === "admin" || admin)
        ? app.confirm(admin ? "Take founder access from " + title + "?" : "Make " + title + " a founder?", admin ? "They can’t manage BMC+ or sign in to bmcOS anymore." : "They can change everything, here and on the site, including other accounts, and sign in to bmcOS.", admin ? "Take it away" : "Make founder", save) : save()
}
