import QtQuick
import BMC.System
import "hub.js" as Words
// One episode, or the one video of a movie or skit. A row without an id is a new one, maybe with its video already picked.
HubSheet {
    id: f
    property var app
    property var row
    property var show
    readonly property bool old: !!row?.id
    readonly property var into: HubData.series.find(s => s.id === to.value) ?? show
    readonly property bool one: into ? Words.oneVideo(into) : false
    title: old ? "Edit " + row.name : "Add from library"
    yes: old ? "Save" : "Add"
    fits: name.text.trim() !== "" && to.value !== "" && Number(number.text) > 0 && !aired.problem
    readonly property int nextNumber: into ? Math.max(0, ...HubData.episodes.filter(e => e.series_id === into.id).map(e => e.number)) + 1 : 1
    HubPick { id: to; label: "Show"; options: HubData.series.map(s => ({ id: s.id, name: s.name })); value: f.row?.series_id ?? f.show?.id ?? HubData.series[0]?.id ?? ""; onPicked: f.dirty = true }
    HubPick { id: video; label: "Video"; options: [{ id: "", name: "No video yet" }].concat((HubData.videos ?? []).map(v => ({ id: v.name, name: Words.titleOf(v.name) + " (" + Words.sizeText(v.size) + ")" }))).concat(f.row?.video_key && !(HubData.videos ?? []).some(v => v.name === f.row.video_key) ? [{ id: f.row.video_key, name: Words.titleOf(f.row.video_key) + " (not in the library)" }] : []); value: f.row?.video_key ?? ""; onPicked: f.dirty = true }
    HubWell { id: name; label: "Title"; most: 160; text: f.row?.name ?? ""; onTyped: f.dirty = true }
    HubWell { id: about; label: "Description"; lines: 3; most: 2000; text: f.row?.description ?? ""; onTyped: f.dirty = true }
    Row { width: parent.width; spacing: 12
        HubWell { id: number; visible: !f.one; width: (parent.width - 12) / 2; label: "Episode number"; most: 4; text: String(f.old ? f.row.number : f.nextNumber); onTyped: f.dirty = true; problem: Number(text) > 0 && /^\d+$/.test(text) ? "" : "Use a number, 1 or higher." }
        HubPick { id: rate; width: (parent.width - 12) / 2; label: "Rating"; options: [{ id: "", name: "Same as the show" }].concat(Words.RATINGS.map(x => ({ id: x, name: x === "NR" ? "Not rated" : x }))); value: f.row?.rating ?? ""; onPicked: f.dirty = true } }
    HubPicture { id: pic; label: "Thumbnail"; url: HubData.picture(f.row?.thumbnail_url); chooser: f.app.chooser; info: "Wide, 16:9."; onTouchedChanged: f.dirty = true }
    HubWell { id: aired; label: "First aired"; hint: "2026-12-29"; most: 10; text: f.row?.aired_on ?? ""; info: "Year, month and day. Leave it empty if you don’t want a date shown."; problem: !text.trim() || Words.realDay(text.trim()) ? "" : "Write it like 2026-12-29."; onTyped: f.dirty = true }
    HubTicks { id: warn; label: "Content warnings"; options: Words.WARNINGS; value: (f.row?.advisory ?? "").split(",").map(x => x.trim()).filter(x => x); onPicked: f.dirty = true }
    Line { title: "On the site"; info: on.on ? "Viewers can watch it." : "Only founders see it here."; first: true; Switch { id: on; on: f.row?.published ?? false; label: "On the site"; onFlipped: v => { on.on = v; f.dirty = true } } }
    HubWhen { id: at; visible: !on.on; label: "Publish by itself on"; needed: false; at: f.row?.publish_at && !f.row.published ? new Date(f.row.publish_at).getTime() : 0; info: "Leave this empty to publish it yourself."; onPicked: f.dirty = true }
    extra: Btn { visible: f.old; label: "Delete"; icon: "trash"; onClicked: f.app.confirm("Delete " + f.row.name + "?", "The video file stays in your library.", "Delete", () => { const r = f.row; f.closed(); HubData.remove("episodes", r, r.name) }) }
    onGo: {
        busy = true
        const v = { name: name.text.trim(), description: about.text.trim(), video_key: video.value || null, rating: rate.value, published: on.on, publish_at: !on.on && at.at ? new Date(at.at).toISOString() : null, number: Number(number.text) }
        v.series_id = to.value; v.aired_on = aired.text.trim() || null; v.advisory = warn.value.join(", ")
        if (old && to.value !== row.series_id && HubData.episodes.some(e => e.series_id === to.value && e.number === v.number)) v.number = nextNumber   // its number is taken there
        if (old && v.video_key !== row.video_key) v.duration_seconds = null   // it was the old video's length
        if (pic.gone) v.thumbnail_url = null
        const steps = []
        if (pic.file) steps.push(done => Hub.storePicture("art", "", pic.file, 1920, 1920, false, (bad, path) => { if (!bad) v.thumbnail_url = HubData.art(path); done(bad) }))
        steps.push(done => HubData.put("episodes", old ? row.id : "", v, done))
        HubData.chain(steps, bad => { if (bad) { fail(bad); return } HubData.said(v.name + (old ? " is saved." : " is added."), false, null); HubData.load(); closed() })
    }
}
