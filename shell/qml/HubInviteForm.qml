import QtQuick
// Sends the site's own invitation email.
HubSheet {
    id: f
    property var app
    title: "Invite someone"; yes: "Send invite"
    fits: /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(mail.text.trim())
    HubWell { id: mail; label: "Their email"; most: 200; onTyped: f.dirty = true; onAccepted: if (f.fits) f.go() }
    T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "BMC+ emails them a link to make an account. They start as a viewer. To give them more, open their account here afterwards." }
    onGo: { busy = true; HubData.ask("POST", "site:invite", { email: mail.text.trim() }, bad => { if (bad) { fail(bad); return } HubData.said("The invite is on its way to " + mail.text.trim() + ".", false, null); HubData.loadAccounts(); closed() }) }
}
