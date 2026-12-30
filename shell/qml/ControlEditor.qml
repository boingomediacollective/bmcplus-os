import QtQuick
import BMC.System
// Choosing and arranging what is in the control center and the top bar.
Glass {
    id: e
    tint: Theme.panel
    width: Math.min(1120, parent.width - 48); height: Math.min(740, parent.height - 90)
    property int group: -1
    property string dragged
    property point at
    readonly property var before: ({ controls: null, bar: null })
    function show() { before.controls = Shell.controls; before.bar = Shell.barControls; query.text = ""; group = -1; query.forceActiveFocus() }
    function leave() { Shell.pane = "" }
    MouseArea { anchors.fill: parent }
    readonly property var shown: {
        const q = query.text.trim().toLowerCase()
        return Tiles.all.filter(t => Tiles.works(t) && (group < 0 || t.group === group) && (!q || t.name.toLowerCase().includes(q) || Tiles.groups[t.group].toLowerCase().includes(q)))
    }
    function put(id) { grid.add(id, -1) }
    // Left: the kinds of control.
    Column {
        id: kinds
        x: 16; y: 16; width: 186; spacing: 2
        Item {
            width: parent.width; height: 44
            Rectangle { width: parent.width; height: 34; radius: 9; color: Theme.inputFill; border.color: Theme.ring }
            Glyph { name: "search"; size: 15; x: 10; y: 10 }
            TextInput { id: query; x: 32; y: 8; width: parent.width - 40; color: Theme.ink; font.family: "Geist"; font.pixelSize: 14; clip: true; Accessible.name: "Search controls"; onTextChanged: e.group = -1; T { visible: !query.text; quiet: true; text: "Search controls" } }
        }
        Repeater {
            model: ["All controls"].concat(Tiles.groups)
            Press {
                id: k
                required property string modelData
                required property int index
                readonly property bool on: e.group === index - 1
                width: kinds.width; height: 34; radius: 8; ringInside: true; label: modelData; onClicked: e.group = index - 1
                Rectangle { anchors.fill: parent; radius: 8; color: k.on ? Theme.on : k.hovered ? Theme.fill2 : "transparent" }
                T { x: 12; text: k.modelData; color: k.on ? Theme.pickInk : Theme.ink; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
            }
        }
    }
    Rectangle { x: 216; y: 1; width: 1; height: parent.height - 2; color: Theme.fill2 }
    // Middle: everything there is.
    Flickable {
        id: shelf
        anchors { left: parent.left; leftMargin: 232; right: right.left; rightMargin: 20; top: parent.top; topMargin: 14; bottom: foot.top; bottomMargin: 8 }
        contentHeight: flow.implicitHeight + 10; clip: true; boundsBehavior: Flickable.StopAtBounds
        Flow {
            id: flow
            width: parent.width; spacing: 14; topPadding: 6
            Repeater {
                model: e.shown
                Column {
                    id: item
                    required property var modelData
                    readonly property bool inside: Shell.controls.some(c => c.id === modelData.id)
                    spacing: 4; width: modelData.sizes[0] === "s" ? 88 : 172
                    Item {
                        width: parent.width - 8; height: 74
                        Tile { id: tile; anchors.fill: parent; app: item.modelData.id; size: item.modelData.sizes[0] === "s" ? "s" : "w"; still: true; opacity: item.inside ? .45 : 1 }
                        Press {
                            id: ph
                            anchors.fill: parent; radius: 18; solid: true; label: item.modelData.name + (item.inside ? ", already there" : ", add")
                            onClicked: item.inside ? 0 : e.put(item.modelData.id)
                        }
                        DragHandler {
                            id: dh
                            target: null
                            onActiveChanged: if (active) e.dragged = item.modelData.id; else { e.land(); e.dragged = "" }
                            onCentroidChanged: if (active) e.move(item.mapToItem(e, 0, 0), centroid.position)
                        }
                        Rectangle {
                            x: parent.width - 16; y: -6; width: 22; height: 22; radius: 11; color: item.inside ? Theme.fill2 : Theme.main; border.width: 2; border.color: Theme.solid
                            Glyph { name: item.inside ? "check" : "plus"; size: 12; color: item.inside ? Theme.ink : Theme.mainInk; anchors.centerIn: parent }
                        }
                    }
                }
            }
            T { visible: e.shown.length === 0; quiet: true; text: "Nothing matches. Try another word." }
        }
    }
    function move(origin, p) {
        at = Qt.point(origin.x + p.x, origin.y + p.y)
        const g = grid.mapFromItem(e, at.x, at.y)
        grid.at = g.x >= -10 && g.y >= -10 && g.x < grid.width + 10 ? grid.under(g.x, g.y) : -1
        const b = strip.mapFromItem(e, at.x, at.y)
        strip.over = b.x > 0 && b.y > 0 && b.x < strip.width && b.y < strip.height
    }
    function land() {
        const g = right.mapFromItem(e, at.x, at.y)
        if (strip.over) toBar(dragged)
        else if (g.x > 0 && g.y > strip.y + strip.height) grid.add(dragged, grid.at)
        grid.at = -1; strip.over = false
    }
    function toBar(id) { if (!Shell.barControls.includes(id)) Shell.barControls = Shell.barControls.concat([id]) }
    // Right: the real thing.
    Rectangle { anchors { right: right.left; rightMargin: 10 } y: 1; width: 1; height: parent.height - 2; color: Theme.fill2 }
    Item {
        id: right
        anchors { right: parent.right; rightMargin: 18; top: parent.top; topMargin: 14; bottom: foot.top; bottomMargin: 8 } width: grid.implicitWidth + 16
        T { text: "In the top bar"; font.weight: Font.DemiBold }
        Rectangle {
            id: strip
            property bool over: false
            y: 26; width: parent.width; height: 48; radius: 12; color: over ? Theme.fill2 : Theme.fill; border.color: over ? Theme.on : Theme.ring; border.width: over ? 2 : 1
            Row {
                x: 10; spacing: 10; anchors.verticalCenter: parent.verticalCenter
                Repeater {
                    model: Shell.barControls
                    Press {
                        id: bi
                        required property string modelData
                        readonly property var it: Tiles.find(modelData)
                        width: 32; height: 32; radius: 9; label: "Take " + (it?.name ?? "") + " out of the top bar"; onClicked: Shell.barControls = Shell.barControls.filter(x => x !== modelData)
                        Rectangle { anchors.fill: parent; radius: 9; color: Theme.fill2 }
                        AppIcon { visible: !!bi.it?.app; app: bi.it?.app ?? ""; size: 22; anchors.centerIn: parent }
                        Glyph { visible: !bi.it?.app; name: bi.it && !bi.it.app ? Tiles.icon(bi.it) : ""; size: 17; anchors.centerIn: parent }
                        Rectangle { x: -5; y: -5; width: 16; height: 16; radius: 8; color: Theme.main; Glyph { name: "minus"; size: 9; color: Theme.mainInk; anchors.centerIn: parent } }
                    }
                }
            }
            T { visible: Shell.barControls.length === 0; quiet: true; text: "Drag a control here"; font.pixelSize: 13; anchors.centerIn: parent }
        }
        T { y: 90; text: "In the control center"; font.weight: Font.DemiBold }
        Flickable {
            y: 112; width: parent.width; height: parent.height - y; contentHeight: grid.implicitHeight + 18; clip: true; boundsBehavior: Flickable.StopAtBounds; interactive: contentHeight > height
            ControlGrid { id: grid; x: 8; y: 9; editing: true; onMenu: (i, x, y) => { const a = cells.get(i).app; menu.show(Tiles.find(a).sizes.map(s => ({ name: Tiles.names[s], on: cells.get(i).size === s, go: () => resize(i, s) })).concat([{ line: true }, { name: "Also show in the top bar", icon: "up", off: Shell.barControls.includes(a), go: () => e.toBar(a) }, { name: "Take it out", icon: "minus", go: () => drop(i) }]), { x: x, y: y }) } }
        }
    }
    Item {
        id: foot
        anchors { left: parent.left; leftMargin: 232; right: parent.right; rightMargin: 18; bottom: parent.bottom; bottomMargin: 14 } height: 36
        T { quiet: true; text: "Drag a control to where you want it, or press it to add it."; anchors.verticalCenter: parent.verticalCenter; width: parent.width - btns.width - 16; elide: Text.ElideRight }
        Row {
            id: btns; anchors.right: parent.right; spacing: 8
            Btn { label: "Undo changes"; onClicked: { Shell.controls = e.before.controls; Shell.barControls = e.before.bar } }
            Btn { label: "Start over"; onClicked: Shell.resetControls() }
            Btn { label: "Done"; main: true; onClicked: Shell.pane = "quick" }
        }
    }
    Tile { visible: e.dragged !== ""; app: e.dragged; size: e.dragged && Tiles.find(e.dragged).sizes[0] !== "s" ? "w" : "s"; still: true; width: size === "s" ? 74 : 158; height: 74; x: e.at.x - width / 2; y: e.at.y - 37; z: 20
        Rectangle { z: -1; anchors.fill: parent; radius: 18; color: Theme.solid } }
    Pop { id: menu; whole: true }
}
