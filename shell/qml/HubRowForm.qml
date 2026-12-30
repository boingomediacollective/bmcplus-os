import QtQuick
import BMC.System
import "hub.js" as Words
// One row of the site's Home page. Rows that fill themselves can be renamed, given a logo, moved and hidden.
HubSheet {
    id: f
    property var app
    property var row
    readonly property bool own: !row || row.type === "custom"
    property var picked: row?.record?.series_ids ?? []
    title: row ? "Edit row" : "New row"; yes: row ? "Save" : "Add row"
    fits: (!own || name.text.trim() !== "") && (mark.value !== "logo" || logo.file !== "" || !!row?.record?.logo_url && !logo.gone)
    HubWell { id: name; label: "Name"; most: 40; hint: f.own ? "Fan favorites" : f.row.standard; text: f.row ? (f.row.record?.title || (f.own ? "" : f.row.standard)) : ""; onTyped: f.dirty = true }
    HubPick { id: mark; label: "Logo next to the name"; value: f.row ? Words.rowMark(f.row) : "bmc"; onPicked: f.dirty = true
        options: [{ id: "bmc", name: "BMC+" }].concat(HubData.studios.map(s => ({ id: s.id, name: s.name }))).concat([{ id: "logo", name: "A logo of its own" }, { id: "none", name: "No logo" }]) }
    HubPicture { id: logo; whole: true; visible: mark.value === "logo"; label: "Logo"; url: HubData.picture(f.row?.record?.logo_url); chooser: f.app.chooser; info: "A PNG with a see-through background looks best."; onTouchedChanged: f.dirty = true }
    Column { visible: f.row?.type !== "soon" && f.row?.type !== "trailers"; width: parent.width; spacing: 6
        T { text: "Cards"; font.pixelSize: 13; font.weight: Font.Medium }
        Chips { id: shape; value: f.row?.record?.shape || "wide"; options: [{ id: "wide", name: "Wide" }, { id: "tall", name: "Tall, like posters" }]; onPicked: id => { value = id; f.dirty = true } } }
    Column { visible: f.own; width: parent.width; spacing: 0
        T { text: "Titles in it"; font.pixelSize: 13; font.weight: Font.Medium; bottomPadding: 6 }
        T { visible: !HubData.series.length; text: "There are no titles yet."; quiet: true }
        Repeater { model: f.own ? HubData.series : []
            Line { id: one; required property var modelData; required property int index; first: index === 0; title: modelData.name; info: modelData.published ? "" : "Hidden"
                Switch { label: one.title; on: f.picked.includes(one.modelData.id); onFlipped: v => { f.picked = v ? f.picked.concat([one.modelData.id]) : f.picked.filter(x => x !== one.modelData.id); f.dirty = true } } } } }
    Line { first: true; title: "Hide this row"; info: "It stays here, and visitors don’t see it."; Switch { id: hide; label: "Hide this row"; on: f.row?.record?.hidden ?? false; onFlipped: v => { on = v; f.dirty = true } } }
    extra: Btn { visible: !!f.row?.record; label: f.own ? "Delete" : "Undo my changes"; icon: f.own ? "trash" : ""
        onClicked: f.app.confirm(f.own ? "Delete " + f.row.title + "?" : "Put this row back to normal?", f.own ? "Its titles stay where they are." : "It gets its usual name, logo and place again.", f.own ? "Delete" : "Put it back", () => { const r = f.row; f.closed(); HubData.change("DELETE", "rest/v1/home_rows?key=eq." + encodeURIComponent(r.key), null, bad => { HubData.said(bad || (r.type === "custom" ? "The row is deleted." : "The row is back to normal."), !!bad, null); HubData.load() }) }) }
    onGo: {
        busy = true
        const typed = name.text.trim(), v = row ? Words.rowRecord(row) : { key: "custom:" + Hub.newId(), position: 0, logo_url: null }
        Object.assign(v, { title: !own && typed === row.standard ? "" : typed, mark: mark.value, shape: shape.value === "tall" ? "tall" : "", series_ids: picked, hidden: hide.on })
        const steps = []
        if (logo.file && mark.value === "logo") steps.push(done => Hub.storePicture("art", "logo", logo.file, 600, 600, false, (bad, path) => { if (!bad) v.logo_url = HubData.art(path); done(bad) }))
        steps.push(done => HubData.change("POST", "rest/v1/home_rows?on_conflict=key", v, done, "return=representation,resolution=merge-duplicates"))
        HubData.chain(steps, bad => { if (bad) { fail(bad); return } HubData.said("The row is saved.", false, null); HubData.load(); closed() })
    }
}
