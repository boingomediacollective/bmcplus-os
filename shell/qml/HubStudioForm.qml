import QtQuick
import BMC.System
import "hub.js" as Words
// A company with titles on BMC+. BMC+ itself has an empty id; only its tab text can change.
HubSheet {
    id: f
    property var app
    property var row
    readonly property bool bmc: row?.id === ""
    title: !row ? "New company" : "Edit " + row.name; yes: row ? "Save" : "Add"
    fits: name.text.trim() !== ""
    HubWell { id: name; visible: !f.bmc; label: "Name"; most: 40; text: f.row?.name ?? ""; onTyped: f.dirty = true }
    HubPicture { id: logo; whole: true; visible: !f.bmc; label: "Logo"; url: HubData.picture(f.row?.logo_url); chooser: f.app.chooser; info: "A PNG with a see-through background looks best. Without one, the site shows the name."; onTouchedChanged: f.dirty = true }
    HubWell { id: tab; label: "Text on its Discover tab"; hint: "Originals, Films, Presents…"; info: "It stands next to the logo. Leave it empty to show the logo alone."; most: 40; text: f.row ? Words.tabLabel(HubData.rows, f.row.id) : ""; onTyped: f.dirty = true }
    extra: Btn { visible: !!f.row && !f.bmc; label: "Delete"; icon: "trash"; onClicked: f.app.confirm("Delete " + f.row.name + "?", "Its titles stay and move to BMC+ Originals.", "Delete", () => { const r = f.row; f.closed(); HubData.change("DELETE", "rest/v1/studios?id=eq." + r.id, null, bad => { HubData.said(bad || r.name + " was deleted.", !!bad, null); HubData.load() }) }) }
    onGo: {
        busy = true
        const v = { name: name.text.trim() }, steps = []
        let id = row?.id ?? ""
        if (!bmc) {
            if (logo.gone) v.logo_url = null
            if (logo.file) steps.push(done => Hub.storePicture("art", "logo", logo.file, 600, 600, false, (bad, path) => { if (!bad) v.logo_url = HubData.art(path); done(bad) }))
            steps.push(done => HubData.put("studios", id, v, (bad, saved) => { if (saved) id = saved.id; done(bad) }))
        }
        steps.push(done => tab.text.trim() === Words.tabLabel(HubData.rows, id) ? done("") : HubData.change("POST", "rest/v1/home_rows?on_conflict=key", { key: "tab:" + (id || "bmc"), title: tab.text.trim() }, done, "return=representation,resolution=merge-duplicates"))
        HubData.chain(steps, bad => { if (bad) { fail(bad); return } HubData.said((bmc ? "BMC+" : v.name) + " is saved.", false, null); HubData.load(); closed() })
    }
}
