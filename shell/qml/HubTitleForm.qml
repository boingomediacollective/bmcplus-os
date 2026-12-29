import QtQuick
import BMC.System
import "hub.js" as Words
// A series, movie or skit.
HubSheet {
    id: f
    property var app
    property var row
    property string section
    title: row ? "Edit " + row.name : ({ Shows: "New series", Movies: "New movie", Skits: "New skit" })[section]
    yes: row ? "Save" : "Create"
    fits: name.text.trim() !== ""
    HubWell { id: name; label: "Title"; most: 120; text: f.row?.name ?? ""; onTyped: f.dirty = true }
    HubWell { id: about; label: "Description"; lines: 3; most: 2000; text: f.row?.description ?? ""; onTyped: f.dirty = true }
    Row { width: parent.width; spacing: 12
        HubPick { id: sec; width: (parent.width - 12) / 2; label: "Kind"; options: [{ id: "Shows", name: "Series" }, { id: "Movies", name: "Movie" }, { id: "Skits", name: "Skit" }]; value: f.row ? Words.kindOf(f.row) : f.section; onPicked: f.dirty = true }
        HubPick { id: cat; width: (parent.width - 12) / 2; label: "Category"; options: (Words.LABELS.includes(value) || !value ? Words.LABELS : [value].concat(Words.LABELS)).map(x => ({ id: x, name: x })); value: f.row?.category ?? (f.section === "Skits" ? "Skit" : f.section === "Movies" ? "Short Film" : "Culture"); onPicked: f.dirty = true } }
    Row { width: parent.width; spacing: 12
        HubWell { id: year; width: (parent.width - 12) / 2; label: "Year"; most: 9; text: f.row?.year ?? String(new Date().getFullYear()); onTyped: f.dirty = true }
        HubPick { id: rate; width: (parent.width - 12) / 2; label: "Rating"; options: Words.RATINGS.map(x => ({ id: x, name: x === "NR" ? "Not rated" : x })); value: f.row?.rating ?? "NR"; onPicked: f.dirty = true } }
    HubPicture { id: tall; label: "Poster"; shape: 2 / 3; url: HubData.picture(f.row?.cover_url); chooser: f.app.chooser; info: "Upright, 2:3. Used on phones and in rows."; onTouchedChanged: f.dirty = true }
    HubPicture { id: wide; label: "Wide picture"; url: HubData.picture(f.row?.backdrop_url); chooser: f.app.chooser; info: "16:9. Used on computers and at the top of the page."; onTouchedChanged: f.dirty = true }
    HubWhen { id: at; label: "Publish by itself on"; needed: false; at: f.row?.publish_at && !f.row.published ? new Date(f.row.publish_at).getTime() : 0; visible: !f.row?.published; info: "Leave this empty to publish it yourself."; onPicked: f.dirty = true }
    Line { title: "Coming soon"; info: "Announces it on the site before it’s out."; first: true; Switch { id: soon; on: f.row?.coming_soon ?? false; label: "Coming soon"; onFlipped: v => { on = v; f.dirty = true } } }
    HubWell { id: soonText; visible: soon.on; label: "When it comes"; hint: "January 2027"; most: 60; text: f.row?.coming_when ?? ""; onTyped: f.dirty = true }
    onGo: {
        busy = true
        const v = { name: name.text.trim(), description: about.text.trim(), section: sec.value, category: cat.value, year: year.text.trim(), rating: rate.value, coming_soon: soon.on, coming_when: soonText.text.trim() }
        if (!row?.published) v.publish_at = at.at ? new Date(at.at).toISOString() : null
        if (!row) v.published = false
        if (tall.gone) { v.cover_url = null; v.card_tall_url = null }
        if (wide.gone) { v.backdrop_url = null; v.card_wide_url = null }
        const steps = [], pic = (file, w, h, cut, field) => steps.push(done => Hub.storePicture("art", "", file, w, h, cut, (bad, path) => { if (!bad) v[field] = HubData.art(path); done(bad) }))
        if (tall.file) { pic(tall.file, 1920, 1920, false, "cover_url"); pic(tall.file, 800, 1200, true, "card_tall_url") }
        if (wide.file) { pic(wide.file, 1920, 1920, false, "backdrop_url"); pic(wide.file, 1280, 720, true, "card_wide_url") }
        steps.push(done => HubData.put("series", row?.id, v, (bad, saved) => { if (saved) app.chosen = saved.id; done(bad) }))
        HubData.chain(steps, bad => { if (bad) { fail(bad); return } HubData.said(v.name + (row ? " is saved." : " is made. It’s hidden until you publish it."), false, null); HubData.load(); closed() })
    }
}
