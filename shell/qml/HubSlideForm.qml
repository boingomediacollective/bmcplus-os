import QtQuick
import "hub.js" as Words
// What one slide of the banner says. It joins the unpublished banner; nothing goes to the site from here.
HubSheet {
    id: f
    property var app
    property var row
    property var show
    title: "Banner: " + show.name; yes: "Done"
    HubPick { id: mark; label: "Logo it leads with"; value: f.row.mark; onPicked: f.dirty = true
        options: [{ id: "", name: "Its own company (" + HubData.studio(f.show.studio_id) + ")" }, { id: "bmc", name: "BMC+" }].concat(HubData.studios.map(s => ({ id: s.id, name: s.name }))).concat([{ id: "none", name: "No logo" }]) }
    HubWell { id: label; label: "Label"; hint: Words.bannerLabel(f.show); most: 50; text: f.row.label; onTyped: f.dirty = true }
    HubWell { id: line; label: "Line under the title"; hint: "Uses the description"; most: 140; lines: 2; text: f.row.text; onTyped: f.dirty = true }
    T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "Press Publish changes on the Home page when the banner is how you want it." }
    onGo: {
        const now = HubData.banner ?? Words.slides(HubData.series)
        HubData.banner = now.map(s => s.id === row.id ? { id: s.id, mark: mark.value, label: label.text.trim(), text: line.text.trim() } : s)
        closed()
    }
}
