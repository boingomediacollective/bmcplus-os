import QtQuick
// One announcement. A new one stays a draft until it is published on the News page.
HubSheet {
    id: f
    property var app
    property var row
    title: row ? "Edit news" : "Write news"; yes: row ? "Save" : "Save draft"
    fits: head.text.trim() !== ""
    HubWell { id: head; label: "Title"; hint: "What’s new"; most: 100; text: f.row?.title ?? ""; onTyped: f.dirty = true }
    HubWell { id: body; label: "Text"; lines: 8; most: 4000; text: f.row?.body ?? ""; onTyped: f.dirty = true }
    Line { first: true; title: "Show it across the top of the site"; info: "Visitors see the title there while it’s published."; Switch { id: top; label: "Show it across the top of the site"; on: f.row?.banner ?? true; onFlipped: v => { on = v; f.dirty = true } } }
    T { visible: f.row?.published ?? false; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "This one is published, so what you save shows on the site right away." }
    onGo: {
        busy = true
        HubData.put("announcements", row?.id, { title: head.text.trim(), body: body.text.trim(), banner: top.on }, bad => { if (bad) { fail(bad); return } HubData.said(row ? "Saved." : "Saved as a draft. Publish it when you’re ready.", false, null); HubData.load(); closed() })
    }
}
