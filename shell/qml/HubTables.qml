import QtQuick
import QtQuick.Controls.Basic
import BMC.System
import "hub.js" as Words
// The bmcplus.tv database: look through every table a founder may read, and save it as a spreadsheet. Changes are made on the other pages.
Item {
    id: p
    property var app
    property string table: "accounts"
    property string query
    property var rows: null
    property string trouble
    property var open: null            // the row that is shown whole
    readonly property var info: Words.TABLES.find(t => t.id === table)
    readonly property var cols: rows?.length ? Object.keys(rows[0]) : []
    readonly property var list: (rows ?? []).filter(r => Words.matches(query, cols.map(c => Words.cell(r[c]))))
    readonly property int most: 1000
    function width_(c) { return /(^|_)id$|_at$|^last_|joined|until|^day$/.test(c) ? 190 : /url|body|description|notes|path|email/.test(c) ? 260 : 150 }
    function show(c, v) { const t = Words.cell(v); return /^\d{4}-\d\d-\d\dT/.test(t) ? Words.dateText(t, HubData.now) + ", " + Words.clock(new Date(t), Shell.clock24) : t.replace(/\s+/g, " ") }
    function read() {
        const id = table; rows = null; trouble = ""; open = null
        const done = (bad, v) => { if (id !== p.table) return; trouble = bad; rows = bad ? [] : v }
        if (id === "accounts") HubData.ask("POST", "rest/v1/rpc/admin_list_accounts", {}, done)
        else HubData.ask("GET", "rest/v1/" + id + "?select=*&limit=" + most + "&order=" + info.order + (info.up ? "" : ".desc.nullslast"), null, done)
    }
    onTableChanged: { query = ""; find.text = ""; read() }
    Component.onCompleted: read()
    Column {
        id: headPart
        x: 24; y: 14; width: parent.width - 48; spacing: 14
        HubHead { title: "Database"
            Btn { height: 38; label: "Refresh"; onClicked: p.read() }
            Btn { height: 38; label: "Save as spreadsheet"; enabled: p.list.length > 0; onClicked: { const to = Hub.saveText("BMC+ " + p.info.name.toLowerCase() + ".csv", Words.csv(p.list)); HubData.said(to ? "Saved in Downloads." : "It couldn’t be saved. Is there enough room?", !to, null) } } }
        Row { width: parent.width; spacing: 12
            HubPick { width: 240; options: Words.TABLES.map(t => ({ id: t.id, name: t.name })); value: p.table; onPicked: id => p.table = id }
            HubWell { id: find; width: 240; hint: "Search"; onTyped: p.query = text }
            T { height: 38; verticalAlignment: Text.AlignVCenter; quiet: true; text: p.rows === null ? "Reading…" : p.trouble ? "" : p.list.length === p.rows.length ? (p.rows.length >= p.most ? "The latest " + p.most + " rows" : Words.many(p.rows.length, "row")) : p.list.length + " of " + Words.many(p.rows.length, "row") } }
        T { visible: text; width: parent.width; wrapMode: Text.WordWrap; color: Theme.error; text: p.trouble }
        T { visible: p.rows !== null && !p.trouble && !p.list.length; quiet: true; text: p.query ? "Nothing matches." : "This table is empty." }
    }
    Flickable {
        id: side
        visible: p.list.length > 0
        anchors { left: parent.left; right: parent.right; top: headPart.bottom; bottom: parent.bottom; margins: 24; topMargin: 14; bottomMargin: 14 }
        contentWidth: Math.max(width, p.cols.reduce((n, c) => n + p.width_(c), 0)); clip: true; boundsBehavior: Flickable.StopAtBounds; flickableDirection: Flickable.HorizontalFlick
        ScrollBar.horizontal: ScrollBar {}
        Row { id: names; height: 32; Repeater { model: p.cols; T { required property string modelData; text: { const t = modelData.replace(/_/g, " "); return t[0].toUpperCase() + t.slice(1) } quiet: true; font.pixelSize: 13; width: p.width_(modelData); leftPadding: 8; elide: Text.ElideRight } } }
        ListView {
            y: 32; width: side.contentWidth; height: side.height - 32 - 12; clip: true; model: p.list; boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { parent: side.parent; anchors { right: parent.right; rightMargin: 8; top: side.top; topMargin: 32; bottom: side.bottom } }
            delegate: Press {
                id: r
                required property var modelData
                width: ListView.view.width; height: 36; radius: 6; ringInside: true; label: Words.cell(modelData[p.cols[1] ?? p.cols[0]]) || "Row"; onClicked: p.open = modelData
                Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
                Rectangle { anchors { fill: parent; topMargin: 1 } radius: 6; color: r.hovered ? Theme.fill : "transparent" }
                Row { height: parent.height; Repeater { model: p.cols; T { required property string modelData; text: p.show(modelData, r.modelData[modelData]); textFormat: Text.PlainText; width: p.width_(modelData); height: 36; leftPadding: 8; rightPadding: 8; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight } } }
            }
        }
    }
    // One row, whole.
    Rectangle {
        visible: p.open !== null; anchors.fill: parent; color: Theme.light ? "#66ffffff" : "#80000000"; z: 5; focus: visible
        Keys.onEscapePressed: p.open = null
        onVisibleChanged: if (visible) forceActiveFocus()
        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: p.open = null }
        Rectangle {
            width: Math.min(560, parent.width - 48); height: parent.height; anchors.right: parent.right; color: Theme.solid; border.color: Theme.ring
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds }
            T { text: p.info.name; x: 20; y: 18; font.pixelSize: 17; font.weight: Font.DemiBold }
            Btn { label: "Close"; y: 14; anchors { right: parent.right; rightMargin: 16 } onClicked: p.open = null }
            Flickable { anchors { fill: parent; margins: 20; topMargin: 62 } contentHeight: all.implicitHeight; clip: true; ScrollBar.vertical: ScrollBar {}
                Column { id: all; width: parent.width - 12; spacing: 14
                    Repeater { model: p.open ? p.cols : []; Column { id: f; required property string modelData; width: all.width; spacing: 2
                        T { text: f.modelData.replace(/_/g, " "); quiet: true; font.pixelSize: 13 }
                        TextEdit { text: Words.cell(p.open?.[f.modelData]) || "Empty"; readOnly: true; selectByMouse: true; textFormat: TextEdit.PlainText; width: parent.width; wrapMode: TextEdit.Wrap; color: Theme.ink; font.family: "Geist"; font.pixelSize: 14; selectionColor: "#2168eb"; selectedTextColor: "white"; Accessible.name: f.modelData } } } } }
        }
    }
}
