import QtQuick
import BMC.System
import "hub.js" as Words
// Scripts: PDFs both founders can read.
HubPageBody {
    id: s
    property string query
    property string company: "all"
    property string busy
    readonly property var list: HubData.scripts.filter(x => (company === "all" || x.production_company === company) && Words.matches(query, [x.title, x.project, x.notes]))
    function fetch(x) { busy = x.id; Hub.download("scripts", x.file_path, x.file_name || x.title, (bad, file) => { busy = ""; if (bad) HubData.said(bad, true, null); else { HubData.said("Saved in Downloads.", false, null); Shell.openFile(file, "pdf") } }) }
    Spot { parent: s; radius: 0; act: files => { const f = Files.locals(files).find(x => Files.kindAt(x) === "pdf"); if (f) s.app.edit("script", { file: f }); else HubData.said("Scripts have to be PDF files.", true, null) } }
    HubHead { title: "Scripts"; Btn { height: 38; label: "Add a script"; main: true; onClicked: s.app.edit("script") } }
    Item { width: parent.width; height: 38
        Chips { value: s.company; options: [{ id: "all", name: "All" }].concat(Words.COMPANIES); onPicked: id => s.company = id; anchors.verticalCenter: parent.verticalCenter }
        HubWell { width: Math.min(240, parent.width * .35); anchors.right: parent.right; hint: "Search scripts"; text: s.query; onTyped: s.query = text } }
    T { visible: !s.list.length; quiet: true; text: HubData.scripts.length ? "Nothing matches." : "No scripts yet. Add a PDF, or drop one here." }
    Column {
        width: parent.width
        Repeater {
            model: s.list
            Press {
                id: r
                required property var modelData
                required property int index
                width: parent.width; height: Math.max(68, tx.implicitHeight + 22); radius: 8; ringInside: true; label: "Open " + modelData.title; onClicked: if (!s.busy) s.fetch(modelData)
                Rectangle { visible: r.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
                Rectangle { anchors { fill: parent; topMargin: 1 } radius: 8; color: r.hovered ? Theme.fill : "transparent" }
                FileFace { x: 2; size: 44; kind: "pdf"; name: "a.pdf"; anchors.verticalCenter: parent.verticalCenter }
                Column { id: tx; x: 70; spacing: 3; width: parent.width - 80 - tools.width; anchors.verticalCenter: parent.verticalCenter
                    T { text: r.modelData.title; width: parent.width; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.Medium }
                    T { quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight; text: [r.modelData.project, Words.company(r.modelData.production_company), Words.sizeText(r.modelData.file_size), Words.low(Words.dateText(r.modelData.created_at, HubData.now))].filter(x => x).join(", ") }
                    T { visible: text; text: r.modelData.notes ?? ""; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight } }
                Row { id: tools; spacing: 6; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    Btn { label: s.busy === r.modelData.id ? "Opening…" : "Open"; enabled: !s.busy; onClicked: s.fetch(r.modelData) }
                    Btn { label: "Edit"; onClicked: s.app.edit("script", r.modelData) } }
            }
        }
    }
}
