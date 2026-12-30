import QtQuick
import BMC.System
import "hub.js" as Words
// What visitors see first on bmcplus.tv: the big banner, the rows under it, and the companies.
HubPageBody {
    id: p
    property var app
    readonly property var live: Words.slides(HubData.series)
    readonly property var slides: (HubData.banner ?? live).filter(s => HubData.series.some(x => x.id === s.id))
    readonly property var pending: HubData.banner ? Words.bannerChanges(HubData.series, slides) : []
    readonly property var off: HubData.series.filter(s => !slides.some(x => x.id === s.id))
    readonly property var homeRows: Words.homeRows(HubData.studios, HubData.series, HubData.rows)
    property bool busy: false
    property int at: 0
    readonly property var slide: slides[Math.min(at, slides.length - 1)] ?? null
    readonly property var shown: slide ? HubData.series.find(s => s.id === slide.id) : null
    function draft(list) { HubData.banner = list }
    function publish() {
        busy = true
        HubData.chain(pending.map(c => done => HubData.put("series", c.id, c.values, done)), bad => { busy = false; if (!bad) HubData.banner = null; HubData.said(bad || "The banner is on the site.", !!bad, null); HubData.load() })
    }
    function moveRow(from, to) {
        const next = Words.moved(homeRows, from, to).map((r, i) => Object.assign(Words.rowRecord(r), { position: i + 1 }))
        HubData.rows = HubData.rows.filter(r => !next.some(n => n.key === r.key)).concat(next)
        HubData.change("POST", "rest/v1/home_rows?on_conflict=key", next, bad => { if (bad) HubData.said(bad, true, null); HubData.load() }, "return=representation,resolution=merge-duplicates")
    }

    HubHead { title: "Home page"; Btn { height: 38; label: "See it on the site"; icon: "globe"; onClicked: p.app.browse(Hub.site) } }

    // ---- Banner ----
    Item { width: parent.width; height: 38
        T { text: "Banner"; font.pixelSize: 16; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        Row { spacing: 8; anchors.right: parent.right
            Btn { height: 38; visible: p.pending.length > 0; label: "Discard"; enabled: !p.busy; onClicked: p.draft(null) }
            Btn { height: 38; visible: p.pending.length > 0; label: p.busy ? "Publishing…" : "Publish changes"; main: true; enabled: !p.busy; onClicked: p.publish() } } }
    // How the slide looks on a computer.
    Rectangle {
        visible: !!p.shown; width: parent.width; height: Math.min(280, width * .42); radius: 12; color: "#07101f"; clip: true
        Image { id: art; anchors.fill: parent; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 1280; source: HubData.picture(p.shown?.hero_wide_url || p.shown?.backdrop_url || p.shown?.cover_url) }
        Rectangle { anchors.fill: parent; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#e604070f" } GradientStop { position: .75; color: "#0004070f" } } }
        Column {
            x: 28; width: Math.min(420, parent.width * .6); spacing: 8; anchors.verticalCenter: parent.verticalCenter
            T { text: { const m = p.slide?.mark || p.shown?.studio_id || "bmc", l = p.slide?.label || (p.shown ? Words.bannerLabel(p.shown) : ""); return m === "none" ? l : HubData.studio(m) + "  " + l } color: "#c8d3e8"; font.pixelSize: 13; font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
            T { text: p.shown?.name ?? ""; color: "#ffffff"; font.pixelSize: 32; font.weight: Font.Bold; font.letterSpacing: -.8; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
            T { text: p.slide?.text || p.shown?.description || ""; color: "#d6deec"; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight }
        }
        T { visible: p.pending.length > 0; text: "Not on the site yet"; color: "#ffffff"; font.pixelSize: 13; anchors { right: parent.right; top: parent.top; margins: 16 } }
    }
    T { visible: !p.slides.length; quiet: true; text: "Nothing is on the banner. Add a title to it." }
    Column {
        width: parent.width
        Repeater {
            model: p.slides
            Press {
                id: s
                required property var modelData
                required property int index
                readonly property var title: HubData.series.find(x => x.id === modelData.id)
                width: parent.width; height: 60; radius: 8; ringInside: true; label: title?.name ?? ""; onClicked: p.at = index
                Rectangle { visible: s.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
                Rectangle { anchors { fill: parent; topMargin: 1 } radius: 8; color: p.slide?.id === s.modelData.id ? Theme.fill2 : s.hovered ? Theme.fill : "transparent" }
                HubStill { id: st; x: 8; width: 70; height: 40; source: HubData.picture(s.title?.card_wide_url || s.title?.backdrop_url || s.title?.cover_url); anchors.verticalCenter: parent.verticalCenter }
                Column { spacing: 2; anchors { left: st.right; leftMargin: 14; right: tl.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    T { text: s.label; width: parent.width; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.Medium }
                    T { text: s.title && !s.title.published && !s.title.coming_soon ? "Hidden, so it won’t show yet" : s.modelData.text || "Uses its description"; quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
                Row { id: tl; spacing: 6; anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    Btn { label: ""; icon: "up"; enabled: s.index > 0; Accessible.name: "Move up"; onClicked: { p.at = s.index - 1; p.draft(Words.moved(p.slides, s.index, s.index - 1)) } }
                    Btn { label: "Edit"; onClicked: { p.at = s.index; p.app.edit("slide", s.modelData, s.title) } }
                    Btn { label: "Take off"; onClicked: p.draft(p.slides.filter(x => x.id !== s.modelData.id)) } }
            }
        }
    }
    HubPick { visible: p.off.length > 0; width: 280; options: [{ id: "", name: "Add a title to the banner" }].concat(p.off.map(s => ({ id: s.id, name: s.name }))); value: ""; onPicked: id => { if (!id) return; const s = HubData.series.find(x => x.id === id); value = ""; p.draft(p.slides.concat([{ id: id, label: s.hero_label || "", text: s.hero_text || "", mark: s.hero_mark || "" }])); p.at = p.slides.length - 1 } }

    // ---- Rows ----
    Item { width: parent.width; height: 38
        T { text: "Rows"; font.pixelSize: 16; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        Btn { height: 38; label: "New row"; icon: "plus"; anchors.right: parent.right; onClicked: p.app.edit("row") } }
    T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "In the order people see them. A row with nothing published in it stays off the page." }
    Column {
        width: parent.width
        Repeater {
            model: p.homeRows
            Press {
                id: r
                required property var modelData
                required property int index
                width: parent.width; height: 56; radius: 8; ringInside: true; label: modelData.title; onClicked: p.app.edit("row", modelData)
                Rectangle { visible: r.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
                Rectangle { anchors { fill: parent; topMargin: 1 } radius: 8; color: r.hovered ? Theme.fill : "transparent" }
                Column { x: 8; spacing: 2; width: parent.width - rt.width - 26; anchors.verticalCenter: parent.verticalCenter
                    T { text: r.modelData.title; quiet: r.modelData.record?.hidden ?? false; width: parent.width; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.Medium }
                    T { text: (r.modelData.record?.hidden ? "Hidden. " : "") + Words.rowAbout(r.modelData, HubData.studios); quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
                Row { id: rt; spacing: 6; anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    Btn { label: ""; icon: "up"; enabled: r.index > 0; Accessible.name: "Move " + r.label + " up"; onClicked: p.moveRow(r.index, r.index - 1) }
                    Btn { label: "Edit"; onClicked: p.app.edit("row", r.modelData) } }
            }
        }
    }

    // ---- Companies ----
    Item { width: parent.width; height: 38
        T { text: "Companies"; font.pixelSize: 16; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        Btn { height: 38; label: "New company"; icon: "plus"; anchors.right: parent.right; onClicked: p.app.edit("studio") } }
    Column {
        width: parent.width
        Repeater {
            model: [{ id: "", name: "BMC+", logo_url: null }].concat(HubData.studios)
            Press {
                id: c
                required property var modelData
                required property int index
                width: parent.width; height: 56; radius: 8; ringInside: true; label: modelData.name; onClicked: p.app.edit("studio", modelData)
                Rectangle { visible: c.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
                Rectangle { anchors { fill: parent; topMargin: 1 } radius: 8; color: c.hovered ? Theme.fill : "transparent" }
                Rectangle { x: 8; width: 70; height: 38; radius: 5; color: "#0b1322"; anchors.verticalCenter: parent.verticalCenter
                    Glyph { visible: c.index > 0 && !c.modelData.logo_url; name: "film"; size: 18; color: "#a9b4c6"; anchors.centerIn: parent }
                    Image { visible: c.index > 0; anchors { fill: parent; margins: 6 } fillMode: Image.PreserveAspectFit; asynchronous: true; sourceSize.width: 200; source: HubData.picture(c.modelData.logo_url) }
                    T { visible: c.index === 0; text: "BMC+"; color: "#ffffff"; font.weight: Font.Bold; anchors.centerIn: parent } }
                Column { x: 92; spacing: 2; width: parent.width - 180; anchors.verticalCenter: parent.verticalCenter
                    T { text: c.modelData.name; width: parent.width; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.Medium }
                    T { readonly property string tab: Words.tabLabel(HubData.rows, c.modelData.id); text: Words.many(HubData.series.filter(s => (s.studio_id ?? "") === c.modelData.id).length, "title") + (tab ? ", its Discover tab says “" + tab + "”" : ", its Discover tab shows only the logo"); quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
                Btn { label: "Edit"; anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } onClicked: p.app.edit("studio", c.modelData) }
            }
        }
    }
}
