import QtQuick
import BMC.System
import "hub.js" as Words
// A location with its cover and photos.
HubSheet {
    id: f
    property var app
    property var row
    property var added: []             // new photos on this laptop
    property var dropped: []           // ids of photos to take away
    property string made               // if a later step fails, saving again carries on with the location already made
    readonly property bool airbnb: type.value === "Airbnb"
    title: row ? "Edit location" : "Add a location"; yes: row ? "Save" : "Add"
    fits: name.text.trim() !== "" && (airbnb || address.text.trim() !== "") && !maps.problem && !listing.problem
    HubWell { id: name; label: "Name"; hint: "Riverside Park basketball court"; most: 120; text: f.row?.name ?? ""; onTyped: f.dirty = true }
    Row { width: parent.width; spacing: 12
        HubPick { id: type; width: (parent.width - 12) / 2; label: "Kind of place"; options: (Words.PLACES.includes(value) ? Words.PLACES : [value].concat(Words.PLACES)).map(x => ({ id: x, name: x })); value: f.row?.location_type ?? "Other"; onPicked: f.dirty = true }
        HubPick { id: co; width: (parent.width - 12) / 2; label: "Production company"; options: Words.COMPANIES; value: f.row?.production_company ?? "BMC"; onPicked: f.dirty = true } }
    HubWell { id: address; label: f.airbnb ? "Address, if you know it" : "Address"; hint: "123 Main St, Brooklyn, NY 11201"; most: 300; text: f.row && f.row.address !== "Address on the listing" ? f.row.address : ""; onTyped: f.dirty = true }
    HubWell { id: price; label: "Price"; hint: "$250 a night"; most: 80; text: f.row?.price ?? ""; onTyped: f.dirty = true }
    HubWell { id: maps; label: "Map link"; hint: "Leave it empty to search the address"; most: 1000; text: f.row?.maps_url ?? ""; onTyped: f.dirty = true; problem: text.trim() && !/^https:/.test(Words.webLink(text)) ? "Paste a link that starts with https://" : "" }
    HubWell { id: listing; label: "Listing link"; most: 1000; text: f.row?.listing_url ?? ""; onTyped: f.dirty = true; problem: text.trim() && !Words.webLink(text) ? "Paste a link that starts with https://" : "" }
    HubWell { id: about; label: "Description"; lines: 3; most: 4000; text: f.row?.description ?? ""; onTyped: f.dirty = true }
    HubWell { id: shots; label: "Shot ideas"; info: "One on each line."; lines: 3; most: 4000; text: f.row?.shot_ideas ?? ""; onTyped: f.dirty = true }
    HubPicture { id: cover; label: "Cover photo"; url: HubData.links[f.row?.cover_path] ?? ""; chooser: f.app.chooser; onTouchedChanged: f.dirty = true }
    Column {
        width: parent.width; spacing: 8
        T { text: "More photos"; font.pixelSize: 13; font.weight: Font.Medium }
        Flow {
            width: parent.width; spacing: 8
            component Shot: Item { id: sh; property string source; signal out(); width: 96; height: 70
                HubStill { anchors.fill: parent; radius: 7; glyph: "picture"; source: sh.source }
                Press { solid: true; width: 24; height: 24; radius: 12; label: "Take this photo out"; anchors { right: parent.right; top: parent.top; margins: 4 } onClicked: sh.out(); Rectangle { anchors.fill: parent; radius: 12; color: "#cc07101f" } Glyph { name: "close"; size: 13; color: "#ffffff"; anchors.centerIn: parent } } }
            Repeater { model: (f.row?.photos ?? []).filter(p => !f.dropped.includes(p.id)); Shot { required property var modelData; source: HubData.links[modelData.path] ?? ""; onOut: { f.dropped = f.dropped.concat([modelData.id]); f.dirty = true } } }
            Repeater { model: f.added; Shot { required property string modelData; source: Desk.fileUrl(modelData); onOut: f.added = f.added.filter(x => x !== modelData) } }
        }
        Btn { label: "Add photos"; icon: "plus"; onClicked: f.app.chooser.ask(["picture"], true, l => { f.added = f.added.concat(l.filter(x => !f.added.includes(x))); f.dirty = true }) }
    }
    onGo: {
        busy = true
        const v = { name: name.text.trim(), location_type: type.value, production_company: co.value, address: address.text.trim() || "Address on the listing", price: price.text.trim() || null, maps_url: Words.webLink(maps.text) || null, listing_url: Words.webLink(listing.text) || null, description: about.text.trim(), shot_ideas: shots.text.split("\n").map(x => x.trim()).filter(x => x).join("\n") }
        const steps = [], away = []
        if (row) v.updated_at = new Date().toISOString()
        if (cover.file) steps.push(done => Hub.storePicture("scouting", Session.userId, cover.file, 1600, 1600, false, (bad, path) => { if (!bad) { v.cover_path = path; if (row?.cover_path) away.push(row.cover_path) } done(bad) }))
        else if (cover.gone && row?.cover_path) { v.cover_path = null; away.push(row.cover_path) }
        steps.push(done => HubData.put("locations", row?.id || made, v, (bad, saved) => { if (saved) made = saved.id; done(bad) }))
        for (const p of (row?.photos ?? []).filter(x => dropped.includes(x.id))) steps.push(done => HubData.change("DELETE", "rest/v1/location_photos?id=eq." + p.id, null, bad => { if (!bad) away.push(p.path); done(bad) }))
        const start = Math.max(0, ...(row?.photos ?? []).map(p => p.position + 1))
        added.forEach((file, i) => steps.push(done => Hub.storePicture("scouting", Session.userId, file, 1600, 1600, false, (bad, path) => bad ? done(bad) : HubData.put("location_photos", "", { location_id: made, path: path, position: start + i }, oops => { if (!oops) added = added.filter(x => x !== file); done(oops) }))))
        HubData.chain(steps, bad => {
            if (away.length) HubData.ask("DELETE", "storage/v1/object/scouting", { prefixes: away }, () => {})
            HubData.load()
            if (bad) { fail(bad); return }
            HubData.said(v.name + (row ? " is saved." : " is added."), false, null); app.place = made; closed()
        })
    }
}
