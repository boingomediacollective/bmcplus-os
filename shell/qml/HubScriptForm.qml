import QtQuick
import BMC.System
import "hub.js" as Words
// A script: its PDF and what it is for. A row without an id is a file that was dropped in.
HubSheet {
    id: f
    property var app
    property var row
    property string file: row?.file ?? ""
    readonly property bool old: !!row?.id
    title: old ? "Edit script" : "Add a script"; yes: old ? "Save" : "Add"
    fits: name.text.trim() !== "" && (old || file !== "")
    function take(p) { file = p; dirty = true; if (!name.text.trim()) name.text = Words.titleOf(p) }
    Component.onCompleted: if (file && !old) name.text = Words.titleOf(file)
    Rectangle {
        visible: !f.old; width: parent.width; height: 64; radius: 12; color: Theme.fill; border.color: Theme.ring
        T { x: 14; width: parent.width - 150; elide: Text.ElideMiddle; quiet: !f.file; text: f.file ? f.file.split("/").pop() : "A PDF, up to 25 MB"; anchors.verticalCenter: parent.verticalCenter }
        Btn { label: f.file ? "Change" : "Choose PDF"; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } onClicked: f.app.chooser.ask(["pdf"], false, l => f.take(l[0])) }
        Spot { radius: 12; act: files => { const p = Files.locals(files).find(x => Files.kindAt(x) === "pdf"); if (p) f.take(p) } }
    }
    HubWell { id: name; label: "Title"; most: 160; text: f.row?.title ?? ""; onTyped: f.dirty = true }
    HubWell { id: project; label: "Project"; hint: "Series, episode or film"; most: 160; text: f.row?.project ?? ""; onTyped: f.dirty = true }
    HubPick { id: co; label: "Production company"; options: Words.COMPANIES; value: f.row?.production_company ?? "BMC"; onPicked: f.dirty = true }
    HubWell { id: notes; label: "Notes"; lines: 4; most: 4000; hint: "Synopsis, characters, locations…"; text: f.row?.notes ?? ""; onTyped: f.dirty = true }
    extra: Btn { visible: f.old; label: "Delete"; icon: "trash"; onClicked: f.app.confirm("Delete " + f.row.title + "?", "The PDF is deleted too. This can’t be undone.", "Delete", () => {
        const r = f.row; f.closed()
        HubData.change("DELETE", "rest/v1/scripts?id=eq." + r.id, null, bad => { if (!bad) HubData.ask("DELETE", "storage/v1/object/scripts", { prefixes: [r.file_path] }, () => {}); HubData.said(bad || r.title + " was deleted.", !!bad, null); HubData.load() })
    }) }
    onGo: {
        busy = true
        const v = { title: name.text.trim(), project: project.text.trim(), notes: notes.text.trim(), production_company: co.value }, steps = []
        if (old) v.updated_at = new Date().toISOString()
        else steps.push(done => Hub.storePdf(file, (bad, path) => { v.file_path = path; v.file_name = file.split("/").pop(); v.file_size = Hub.fileSize(file); done(bad) }))
        steps.push(done => HubData.put("scripts", old ? row.id : "", v, bad => { if (bad && !old) HubData.ask("DELETE", "storage/v1/object/scripts", { prefixes: [v.file_path] }, () => {}); done(bad) }))
        HubData.chain(steps, bad => { if (bad) { fail(bad); return } HubData.said(v.title + (old ? " is saved." : " is added."), false, null); HubData.load(); closed() })
    }
}
