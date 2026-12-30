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
    fits: name.text.trim() !== "" && (sec.value !== "+" || ownSec.text.trim() !== "")
    property var credits: (row?.credits ?? []).map(c => ({ role: c.role, name: c.name }))
    property bool more: false          // the parts most titles never need
    readonly property var sections: ["Shows", "Movies", "Skits"].concat(HubData.series.map(s => s.section).filter((s, i, all) => s && !["Shows", "Movies", "Skits"].includes(s) && all.indexOf(s) === i))
    readonly property var trailers: { const all = HubData.videos ?? [], first = all.filter(v => /^Trailers\//.test(v.name) || /trailer/i.test(v.name)); return first.concat(all.filter(v => !first.includes(v))) }
    HubWell { id: name; label: "Title"; most: 120; text: f.row?.name ?? ""; onTyped: f.dirty = true }
    HubWell { id: about; label: "Description"; lines: 3; most: 2000; text: f.row?.description ?? ""; onTyped: f.dirty = true }
    Row { width: parent.width; spacing: 12
        HubPick { id: sec; width: (parent.width - 12) / 2; label: "Kind"; options: f.sections.map(s => ({ id: s, name: ({ Shows: "Series", Movies: "Movie", Skits: "Skit" })[s] ?? s })).concat([{ id: "+", name: "A new kind…" }]); value: f.row ? f.row.section || "Shows" : f.section; onPicked: f.dirty = true }
        HubPick { id: cat; width: (parent.width - 12) / 2; label: "Category"; options: (Words.LABELS.includes(value) || !value ? Words.LABELS : [value].concat(Words.LABELS)).map(x => ({ id: x, name: x })); value: f.row?.category ?? (f.section === "Skits" ? "Skit" : f.section === "Movies" ? "Short Film" : "Culture"); onPicked: f.dirty = true } }
    HubWell { id: ownSec; visible: sec.value === "+"; label: "Name of the new kind"; hint: "Podcasts"; info: "It gets its own row on the Home page, and holds episodes like a series."; most: 40; onTyped: f.dirty = true }
    HubPick { id: who; label: "Company"; options: [{ id: "", name: "BMC+ Originals" }].concat(HubData.studios.map(s => ({ id: s.id, name: s.name }))); value: f.row?.studio_id ?? ""; onPicked: f.dirty = true }
    Row { width: parent.width; spacing: 12
        HubWell { id: year; width: (parent.width - 12) / 2; label: "Year"; most: 9; text: f.row?.year ?? String(new Date().getFullYear()); onTyped: f.dirty = true }
        HubPick { id: rate; width: (parent.width - 12) / 2; label: "Rating"; options: Words.RATINGS.map(x => ({ id: x, name: x === "NR" ? "Not rated" : x })); value: f.row?.rating ?? "NR"; onPicked: f.dirty = true } }
    HubPicture { id: tall; label: "Poster"; shape: 2 / 3; url: HubData.picture(f.row?.cover_url); chooser: f.app.chooser; info: "Upright, 2:3. Used on phones and in rows."; onTouchedChanged: f.dirty = true }
    HubPicture { id: wide; label: "Wide picture"; url: HubData.picture(f.row?.backdrop_url); chooser: f.app.chooser; info: "16:9. Used on computers and at the top of the page."; onTouchedChanged: f.dirty = true }
    HubWhen { id: at; label: "Publish by itself on"; needed: false; at: f.row?.publish_at && !f.row.published ? new Date(f.row.publish_at).getTime() : 0; visible: !f.row?.published; info: "Leave this empty to publish it yourself."; onPicked: f.dirty = true }
    Line { title: "Coming soon"; info: "Announces it on the site before it’s out."; first: true; Switch { id: soon; on: f.row?.coming_soon ?? false; label: "Coming soon"; onFlipped: v => { on = v; f.dirty = true } } }
    HubWell { id: soonText; visible: soon.on; label: "When it comes"; hint: "January 2027"; most: 60; text: f.row?.coming_when ?? ""; onTyped: f.dirty = true }
    HubPick { id: trail; label: "Trailer"; info: "Upload one on the Uploads page first."; options: [{ id: "", name: "No trailer" }].concat(f.trailers.map(v => ({ id: v.name, name: Words.titleOf(v.name) }))).concat(f.row?.trailer_key && !(HubData.videos ?? []).some(v => v.name === f.row.trailer_key) ? [{ id: f.row.trailer_key, name: Words.titleOf(f.row.trailer_key) + " (not in the library)" }] : []); value: f.row?.trailer_key ?? ""; onPicked: f.dirty = true }
    HubCredits { id: crew; value: f.credits; onTouched: f.dirty = true }
    HubTicks { id: warn; label: "Content warnings"; options: Words.WARNINGS; value: (f.row?.advisory ?? "").split(",").map(x => x.trim()).filter(x => x); onPicked: f.dirty = true }
    HubTicks { id: tags; label: "Tags"; info: value.length > 12 ? "Pick 12 at most." : "They help viewers find it in search."; options: Words.LABELS.concat((f.row?.tags ?? []).filter(t => !Words.LABELS.includes(t))); value: f.row?.tags ?? []; onPicked: { if (value.length > 12) value = value.slice(0, 12); f.dirty = true } }
    Btn { label: f.more ? "Fewer pictures" : "More pictures"; onClicked: f.more = !f.more }
    HubPicture { id: cardWide; visible: f.more; label: "Wide card"; url: HubData.picture(f.row?.card_wide_url); chooser: f.app.chooser; info: "Leave it, and the site cuts it from the wide picture."; onTouchedChanged: f.dirty = true }
    HubPicture { id: cardTall; visible: f.more; label: "Tall card"; shape: 2 / 3; url: HubData.picture(f.row?.card_tall_url); chooser: f.app.chooser; info: "Leave it, and the site cuts it from the poster."; onTouchedChanged: f.dirty = true }
    HubPicture { id: heroWide; visible: f.more; label: "Banner on computers"; url: HubData.picture(f.row?.hero_wide_url); chooser: f.app.chooser; info: "16:9, with room on the left for the words."; onTouchedChanged: f.dirty = true }
    HubPicture { id: heroTall; visible: f.more; label: "Banner on phones"; shape: 2 / 3; url: HubData.picture(f.row?.hero_tall_url); chooser: f.app.chooser; info: "Upright, 2:3."; onTouchedChanged: f.dirty = true }
    onGo: {
        busy = true
        const v = { name: name.text.trim(), description: about.text.trim(), section: sec.value === "+" ? ownSec.text.trim() : sec.value, studio_id: who.value || null, trailer_key: trail.value || null, credits: crew.value.map(c => ({ role: c.role.trim(), name: c.name.trim() })).filter(c => c.role && c.name), advisory: warn.value.join(", "), tags: tags.value, category: cat.value, year: year.text.trim(), rating: rate.value, coming_soon: soon.on, coming_when: soonText.text.trim() }
        if (!row?.published) v.publish_at = at.at ? new Date(at.at).toISOString() : null
        if (!row) v.published = false
        if (tall.gone) { v.cover_url = null; v.card_tall_url = null }
        if (wide.gone) { v.backdrop_url = null; v.card_wide_url = null }
        const steps = [], pic = (file, w, h, cut, field) => steps.push(done => Hub.storePicture("art", "", file, w, h, cut, (bad, path) => { if (!bad) v[field] = HubData.art(path); done(bad) }))
        if (tall.file) { pic(tall.file, 1920, 1920, false, "cover_url"); pic(tall.file, 800, 1200, true, "card_tall_url") }
        if (wide.file) { pic(wide.file, 1920, 1920, false, "backdrop_url"); pic(wide.file, 1280, 720, true, "card_wide_url") }
        for (const [box, field, w, h] of [[cardWide, "card_wide_url", 1280, 720], [cardTall, "card_tall_url", 800, 1200], [heroWide, "hero_wide_url", 1920, 1080], [heroTall, "hero_tall_url", 1080, 1620]]) {
            if (box.file) pic(box.file, w, h, true, field); else if (box.gone) v[field] = null
        }
        steps.push(done => HubData.put("series", row?.id, v, (bad, saved) => { if (saved) app.chosen = saved.id; done(bad) }))
        HubData.chain(steps, bad => { if (bad) { fail(bad); return } HubData.said(v.name + (row ? " is saved." : " is made. It’s hidden until you publish it."), false, null); HubData.load(); closed() })
    }
}
