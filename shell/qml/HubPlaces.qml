import QtQuick
import BMC.System
import "hub.js" as Words
// Scouted locations: a wall of covers, and one location with its photos and shot ideas.
HubPageBody {
    id: p
    property string query
    property string type: "all"
    property var photos: []
    property string big
    readonly property var one: HubData.places.find(x => x.id === app?.place) ?? null
    readonly property var list: HubData.places.filter(x => (type === "all" || x.location_type === type) && Words.matches(query, [x.name, x.address, x.location_type, x.price ?? ""]))
    readonly property string oneId: one?.id ?? ""
    readonly property string seen: one ? one.id + one.updated_at : ""
    onSeenChanged: {
        photos = []; big = ""; contentY = 0
        const id = oneId
        if (id) HubData.ask("GET", "rest/v1/location_photos?select=*&order=position,created_at&location_id=eq." + id, null, (bad, v) => { if (!bad && id === oneId) { photos = v; HubData.sign(v.map(x => x.path)) } })
    }
    readonly property var gallery: one ? [one.cover_path].concat(photos.map(x => x.path)).filter((x, i, l) => x && l.indexOf(x) === i) : []

    // ---- All ----
    HubHead { visible: !p.one; title: "Locations"; Btn { height: 38; label: "Add a location"; main: true; onClicked: p.app.edit("place") } }
    Item { visible: !p.one; width: parent.width; height: 38
        HubPick { width: 190; options: [{ id: "all", name: "All locations" }].concat(Words.PLACES.filter(t => HubData.places.some(x => x.location_type === t)).map(t => ({ id: t, name: t }))); value: p.type; onPicked: id => p.type = id }
        HubWell { width: Math.min(260, parent.width * .4); anchors.right: parent.right; hint: "Search name or address"; text: p.query; onTyped: p.query = text } }
    T { visible: !p.one && !p.list.length; quiet: true; text: HubData.places.length ? "Nothing matches." : "No locations yet." }
    Grid {
        id: grid
        visible: !p.one; width: parent.width; columns: Math.max(1, Math.floor((width + 14) / 250)); spacing: 14
        Repeater {
            model: p.list
            Press {
                id: r
                required property var modelData
                width: Math.floor((grid.width - (grid.columns - 1) * 14) / grid.columns); height: width * .62 + 62; radius: 12; label: modelData.name; onClicked: p.app.place = modelData.id
                Rectangle { anchors.fill: parent; radius: 12; color: r.hovered ? Theme.fill2 : Theme.fill }
                HubStill { x: 6; y: 6; width: parent.width - 12; height: r.width * .62 - 6; radius: 8; glyph: "place"; source: HubData.links[r.modelData.cover_path] ?? "" }
                Column { x: 14; spacing: 2; width: parent.width - 28; anchors { bottom: parent.bottom; bottomMargin: 10 }
                    T { text: r.modelData.name; width: parent.width; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.Medium }
                    T { text: r.modelData.location_type + ", " + r.modelData.address; quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
            }
        }
    }

    // ---- One ----
    Flow {
        visible: !!p.one; width: parent.width; spacing: 8
        Btn { height: 38; label: "All locations"; icon: "back"; onClicked: p.app.place = "" }
        Btn { height: 38; visible: p.one?.address !== "Address on the listing" || !!Words.webLink(p.one?.maps_url); label: "Open map"; icon: "place"; onClicked: p.app.browse(Words.mapLink(p.one)) }
        Btn { height: 38; visible: Words.webLink(p.one?.listing_url) !== ""; label: "Open listing"; icon: "globe"; onClicked: p.app.browse(Words.webLink(p.one.listing_url)) }
        Btn { height: 38; label: "Edit"; icon: "edit"; onClicked: p.app.edit("place", Object.assign({ photos: p.photos }, p.one)) }
        Btn { height: 38; label: "Delete"; icon: "trash"; onClicked: p.app.confirm("Delete " + p.one.name + "?", "Its photos are deleted too. This can’t be undone.", "Delete", () => {
            const id = p.one.id, name = p.one.name, files = p.gallery
            HubData.change("DELETE", "rest/v1/locations?id=eq." + id, null, bad => {
                if (!bad) { p.app.place = ""; if (files.length) HubData.ask("DELETE", "storage/v1/object/scouting", { prefixes: files }, () => {}) }
                HubData.said(bad || name + " was deleted.", !!bad, null); HubData.load()
            })
        }) }
    }
    HubStill { visible: !!p.one; width: parent.width; height: Math.min(360, width * .5); radius: 12; glyph: "place"; source: HubData.links[p.big || p.gallery[0]] ?? "" }
    Flow {
        visible: p.gallery.length > 1; width: parent.width; spacing: 8
        Repeater { model: p.gallery; Press { id: th; required property string modelData; required property int index; readonly property bool on: modelData === (p.big || p.gallery[0]); width: 92; height: 62; radius: 7; label: "Photo " + (index + 1); onClicked: p.big = modelData
            HubStill { anchors.fill: parent; radius: 7; glyph: "picture"; source: HubData.links[th.modelData] ?? "" }
            Rectangle { visible: th.on; anchors.fill: parent; radius: 7; color: "transparent"; border.width: 3; border.color: Theme.on } } }
    }
    Column {
        visible: !!p.one; width: Math.min(parent.width, 680); spacing: 6
        T { text: p.one?.name ?? ""; font.pixelSize: 24; font.weight: Font.DemiBold; width: parent.width; wrapMode: Text.WordWrap }
        T { text: p.one?.address ?? ""; font.pixelSize: 15; width: parent.width; wrapMode: Text.WordWrap }
        T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: p.one ? [p.one.location_type, Words.company(p.one.production_company), p.one.price].filter(x => x).join(", ") : "" }
        T { visible: text; topPadding: 8; text: p.one?.description ?? ""; width: parent.width; wrapMode: Text.WordWrap }
        T { visible: shots.count > 0; topPadding: 12; text: "Shot ideas"; font.pixelSize: 16; font.weight: Font.DemiBold }
        Repeater { id: shots; model: (p.one?.shot_ideas ?? "").split("\n").filter(x => x.trim()); T { required property string modelData; text: "•  " + modelData.trim(); width: parent.width; wrapMode: Text.WordWrap } }
    }
}
