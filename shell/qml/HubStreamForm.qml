import QtQuick
import BMC.System
// A planned live.
HubSheet {
    id: f
    property var app
    property var row
    title: row ? "Edit live" : "Plan a live"; yes: row ? "Save" : "Plan it"
    readonly property bool late: at.at > 0 && at.at < HubData.now - 60000 && !(row?.starts_at && new Date(row.starts_at).getTime() === at.at)
    fits: name.text.trim() !== "" && !late
    HubWell { id: name; label: "Title"; most: 80; text: f.row?.name ?? HubData.next.name; onTyped: f.dirty = true }
    HubWell { id: about; label: "Description"; lines: 3; most: 500; text: f.row?.description ?? HubData.next.description; onTyped: f.dirty = true }
    HubWhen { id: at; label: "Starts"; needed: false; at: f.row?.starts_at ? new Date(f.row.starts_at).getTime() : 0; info: f.late ? "That time has passed. Pick a later one." : "When you start streaming in OBS around this time, the site uses this title and cover."; onPicked: f.dirty = true }
    HubPicture { id: pic; label: "Cover picture"; url: HubData.picture(f.row ? f.row.background_url : HubData.next.background_url); chooser: f.app.chooser; info: "Wide, 16:9."; onTouchedChanged: f.dirty = true }
    Line { title: "Show it on the site"; info: on.on ? "Viewers see it with a countdown." : "Only founders see it here."; first: true; Switch { id: on; on: f.row?.published ?? true; label: "Show it on the site"; onFlipped: v => { on.on = v; f.dirty = true } } }
    extra: Btn { visible: !!f.row; label: "Delete"; icon: "trash"; onClicked: f.app.confirm("Delete " + f.row.name + "?", "Viewers won’t see it anymore.", "Delete", () => { const r = f.row; f.closed(); HubData.remove("streams", r, r.name) }) }
    onGo: {
        busy = true
        const v = { name: name.text.trim(), description: about.text.trim(), starts_at: at.at ? new Date(at.at).toISOString() : null, published: on.on, background_url: pic.gone ? null : (row ? row.background_url : HubData.next.background_url) }
        const steps = []
        if (pic.file) steps.push(done => Hub.storePicture("art", "", pic.file, 1920, 1920, false, (bad, path) => { if (!bad) v.background_url = HubData.art(path); done(bad) }))
        steps.push(done => HubData.put("streams", row?.id, v, done))
        HubData.chain(steps, bad => { if (bad) { fail(bad); return } HubData.said(row ? "Saved." : v.name + " is planned.", false, null); HubData.load(); closed() })
    }
}
