import QtQuick
import BMC.System
// Fonts: see them in your own words, add your own, remove them again.
FocusScope {
    id: a
    property string family
    property string page: "all"
    property string words
    property int points: 34
    property string problem
    property string peek            // a font file opened from Files, not added yet
    property var inside: []
    property bool sure: false
    readonly property string title: "Fonts"
    readonly property string sample: words || "The quick brown fox jumps over the lazy dog"
    focus: true
    FontBox { id: box }
    readonly property var shown: { const t = find.text.trim().toLowerCase(); return box.families.filter(f => (page === "all" || f.mine) && (!t || f.name.toLowerCase().includes(t))) }
    readonly property bool mine: box.families.some(f => f.name === family && f.mine)
    function show(file) { family = ""; inside = box.peek(file); peek = file; problem = inside.length ? "" : "That font file is damaged, or not a font." }
    function add(files) { problem = box.add(files); if (!problem) { page = "mine"; if (peek) { family = inside[0] ?? ""; peek = "" } } }
    Spot { quietly: false; radius: 0; act: files => { const p = Files.locals(files); if (p.length) a.add(p) } }

    SidePane {
        id: side
        width: Math.max(210, Math.min(270, a.width * .32))
        SearchBox { id: find; width: parent.width; hint: "Search fonts" }
        Chips { id: which; y: 44; options: [{ id: "all", name: "All" }, { id: "mine", name: "Added by you" }]; value: a.page; onPicked: id => a.page = id }
        ListView {
            id: list
            anchors { fill: parent; topMargin: 84; bottomMargin: 44 } clip: true; model: a.shown; boundsBehavior: Flickable.StopAtBounds
            delegate: SideTab {
                id: r
                required property var modelData
                label: modelData.name; height: 38; on: a.family === modelData.name; onClicked: { a.family = modelData.name; a.peek = ""; a.problem = "" }
            }
        }
        T { visible: list.count === 0; text: a.page === "mine" && !find.text ? "Fonts you add show up here." : "No font by that name."; quiet: true; width: parent.width - 20; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter; anchors.centerIn: parent }
        Btn { label: "Find fonts in Files"; icon: "files"; anchors.bottom: parent.bottom; onClicked: Shell.open("files") }
    }
    Item {
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom }
        readonly property string now: a.peek ? a.inside[0] ?? "" : a.family
        id: view
        Column {
            visible: !view.now; anchors.centerIn: parent; spacing: 10; width: parent.width - 60
            AppIcon { app: "fonts"; size: 84; anchors.horizontalCenter: parent.horizontalCenter }
            T { text: a.problem || "Pick a font, or drop font files here to add them."; color: a.problem ? Theme.error : Theme.quiet; width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter }
        }
        Item {
            visible: view.now !== ""; anchors { fill: parent; margins: 22 }
            T { id: name; text: view.now; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; width: parent.width - act.width - 12; elide: Text.ElideRight }
            Row { id: act; anchors.right: parent.right; spacing: 8
                Btn { visible: a.peek !== ""; main: true; label: box.has(a.peek) ? "Already added" : "Add this font"; enabled: !box.has(a.peek); onClicked: a.add([a.peek]) }
                Btn { visible: !a.peek && a.mine; label: "Remove"; icon: "trash"; onClicked: a.sure = true } }
            T { id: sub; y: 36; text: a.problem || (a.peek ? "From " + a.peek.split("/").pop() : a.mine ? "Added by you. Every app can use it the next time it opens." : "Comes with bmcOS"); color: a.problem ? Theme.error : Theme.quiet }
            Row { id: bar; y: 68; spacing: 10; width: parent.width
                Field { label: "Your own words"; hint: "Type your own words"; width: parent.width - 170; height: 40; onTextChanged: a.words = text }
                Slide { label: "Size"; width: 150; value: (a.points - 12) / 108; onMoved: v => a.points = Math.round(12 + v * 108); anchors.verticalCenter: parent.verticalCenter } }
            Flickable {
                anchors { top: bar.bottom; topMargin: 18; left: parent.left; right: parent.right; bottom: parent.bottom } clip: true; contentHeight: col.implicitHeight; boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: col
                    width: parent.width; spacing: 16
                    Repeater {
                        model: (view.now, box.styles(view.now))
                        Column {
                            required property string modelData
                            width: col.width; spacing: 4
                            T { text: parent.modelData; quiet: true; font.pixelSize: 13 }
                            Text { text: a.sample; textFormat: Text.PlainText; color: Theme.ink; width: parent.width; wrapMode: Text.Wrap; renderType: Text.QtRendering; font.family: view.now; font.styleName: parent.modelData; font.pixelSize: a.points }
                        }
                    }
                    Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
                    Text { text: "ABCDEFGHIJKLMNOPQRSTUVWXYZ\nabcdefghijklmnopqrstuvwxyz\n0123456789 &@!?%$#()“”"; textFormat: Text.PlainText; color: Theme.ink; width: parent.width; wrapMode: Text.WrapAnywhere; renderType: Text.QtRendering; font.family: view.now; font.pixelSize: 24; lineHeight: 1.25 }
                }
            }
        }
    }
    Ask { shown: a.sure; title: "Remove " + a.family + "?"; body: "Documents that use it will show another font. The file goes to the trash."; yes: "Remove"; onAnswered: ok => { a.sure = false; if (ok) { a.problem = box.remove(a.family); if (!a.problem) a.family = "" } } }
}
