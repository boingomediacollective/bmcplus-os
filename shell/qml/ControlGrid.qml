import QtQuick
import BMC.System
// The controls as they were arranged. While editing they can be dragged, resized and taken out.
Item {
    id: g
    property bool editing: false
    property int cell: 74
    property int gap: 10
    readonly property int step: cell + gap
    property int rev: 0
    property int held: -1
    property int at: -1              // where something dragged in from the gallery would land
    signal more(string page)
    signal menu(int index, real x, real y)
    readonly property var lay: (rev, Tiles.pack(sizes()))
    property ListModel cells: ListModel {}
    function sizes() { const l = []; for (let i = 0; i < cells.count; i++) l.push(cells.get(i).size); return l }
    readonly property string there: editing ? "" : Shell.controls.filter(c => Tiles.works(Tiles.find(c.id))).map(c => c.id).join()   // speakers and radios come and go
    onThereChanged: take()
    function take() {
        const now = Shell.controls.filter(c => { const t = Tiles.find(c.id); return t && (editing || Tiles.works(t)) })
        if (JSON.stringify(now) === JSON.stringify(list())) return
        cells.clear()
        for (const c of now) cells.append({ app: c.id, size: c.size })
        rev++
    }
    function list() { const l = []; for (let i = 0; i < cells.count; i++) l.push({ id: cells.get(i).app, size: cells.get(i).size }); return l }
    function keep() { rev++; Shell.controls = list() }
    function drop(i) { const a = cells.get(i).app; Shell.controls = Shell.controls.filter(c => c.id !== a) }
    function resize(i, size) { cells.setProperty(i, "size", size); keep() }
    function shift(i, to) { if (to < 0 || to >= cells.count || to === i) return false; cells.move(i, to, 1); rev++; return true }
    // The control under a point, or the end of the list.
    function under(x, y) {
        const s = lay.spots
        for (let i = 0; i < s.length; i++) if (x >= s[i].x * step - gap / 2 && x < (s[i].x + s[i].w) * step - gap / 2 && y >= s[i].y * step - gap / 2 && y < (s[i].y + s[i].h) * step - gap / 2) return i
        return -1
    }
    function add(id, i) {
        for (let k = 0; k < cells.count; k++) if (cells.get(k).app === id) { if (i >= 0) { shift(k, i); keep() } return }
        cells.insert(i >= 0 ? i : cells.count, { app: id, size: Tiles.find(id).sizes[0] }); keep()
    }
    implicitWidth: 4 * step - gap
    implicitHeight: Math.max(1, lay.rows + (editing ? 1 : 0)) * step - gap
    onEditingChanged: take()
    Component.onCompleted: take()
    Connections { target: Shell; function onControlsChanged() { g.take() } }
    Repeater {   // the empty places
        model: g.editing ? (g.lay.rows + 1) * 4 : 0
        Rectangle { required property int index; x: (index % 4) * g.step; y: Math.floor(index / 4) * g.step; width: g.cell; height: g.cell; radius: 18; color: "transparent"; border.color: Theme.ring; opacity: .7 }
    }
    Repeater {
        model: g.cells
        Item {
            id: c
            required property int index
            required property string app
            required property string size
            readonly property var spot: g.lay.spots[index] ?? { x: 0, y: 0, w: 1, h: 1 }
            readonly property bool carried: g.held === index
            property real dx; property real dy
            width: spot.w * g.step - g.gap; height: spot.h * g.step - g.gap; z: carried ? 5 : focus ? 2 : 1
            x: carried ? dx : spot.x * g.step; y: carried ? dy : spot.y * g.step
            Behavior on x { enabled: !c.carried; NumberAnimation { duration: Theme.quick; easing.type: Easing.OutCubic } }
            Behavior on y { enabled: !c.carried; NumberAnimation { duration: Theme.quick; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: Theme.quick } }
            scale: carried ? 1.04 : 1
            Rectangle { visible: g.editing; anchors.fill: parent; radius: 18; color: Theme.solid; border.width: c.activeFocus || g.at === c.index ? 2 : 0; border.color: g.at === c.index ? Theme.on : Theme.focus }
            Tile { anchors.fill: parent; app: c.app; size: c.size; still: g.editing; onMore: g.more(it.page) }
            activeFocusOnTab: g.editing
            Accessible.role: Accessible.Button; Accessible.ignored: !g.editing
            Accessible.name: (Tiles.find(app)?.name ?? "") + ". Arrow keys move it, plus changes its size, Delete takes it out."
            readonly property var shapes: Tiles.find(app)?.sizes ?? []
            function next() { g.resize(index, shapes[(shapes.indexOf(size) + 1) % shapes.length]) }
            Keys.onPressed: e => {
                if (!g.editing) return
                const by = { [Qt.Key_Left]: -1, [Qt.Key_Up]: -1, [Qt.Key_Right]: 1, [Qt.Key_Down]: 1 }[e.key]
                if (by) { if (g.shift(index, index + by)) g.keep() }
                else if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) g.drop(index)
                else if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal || e.key === Qt.Key_Space) next()
                else return
                e.accepted = true
            }
            TapHandler { acceptedButtons: Qt.RightButton; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: p => { const q = c.mapToItem(null, p.position.x, p.position.y); g.menu(c.index, q.x, q.y) } }
            HoverHandler { enabled: g.editing; cursorShape: Qt.OpenHandCursor }
            MouseArea {
                anchors.fill: parent; enabled: g.editing; visible: enabled; preventStealing: true
                property point from
                onPressed: m => { from = Qt.point(m.x, m.y); c.forceActiveFocus() }
                onPositionChanged: m => {
                    const p = mapToItem(g, m.x, m.y)
                    if (g.held < 0) { if (Math.abs(m.x - from.x) + Math.abs(m.y - from.y) < 8) return; c.dx = c.x; c.dy = c.y; g.held = c.index }
                    c.dx = p.x - from.x; c.dy = p.y - from.y
                    const to = g.under(p.x, p.y)
                    if (to >= 0 && to !== c.index) { const s = g.lay.spots[to]; if (Math.abs(p.x - (s.x + s.w / 2) * g.step) < s.w * g.step * .34) { g.shift(c.index, to); g.held = c.index } }
                    else if (to < 0 && p.y > (g.lay.rows - 0) * g.step - g.gap && c.index < g.cells.count - 1) { g.shift(c.index, g.cells.count - 1); g.held = c.index }
                }
                onReleased: { if (g.held >= 0) { g.held = -1; g.keep() } }
                onCanceled: g.held = -1
            }
            Press {
                visible: g.editing && !c.carried; x: -7; y: -7; width: 24; height: 24; radius: 12; label: "Take out " + (Tiles.find(c.app)?.name ?? ""); solid: true; activeFocusOnTab: false
                onClicked: g.drop(c.index)
                Rectangle { anchors.fill: parent; radius: 12; color: Theme.main; border.color: Theme.solid; border.width: 2 }
                Glyph { name: "minus"; size: 12; color: Theme.mainInk; anchors.centerIn: parent }
            }
            Press {
                visible: g.editing && !c.carried && c.shapes.length > 1; width: 24; height: 24; radius: 12; label: "Change its size"; solid: true; activeFocusOnTab: false
                anchors { right: parent.right; bottom: parent.bottom; margins: -7 }
                onClicked: c.next()
                Rectangle { anchors.fill: parent; radius: 12; color: Theme.main; border.color: Theme.solid; border.width: 2 }
                Glyph { name: "full"; size: 11; color: Theme.mainInk; anchors.centerIn: parent }
            }
        }
    }
}
