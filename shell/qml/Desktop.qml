import QtQuick
import BMC.System
import "hub.js" as Words
// Widgets, the files on the desktop, and the trash bin.
Item {
    id: d
    property date now: new Date()
    readonly property real side: width - 264 * Pref.widgetSize / 100 - 16
    readonly property real k: Pref.deskIcon / 100
    readonly property int cw: Math.round(104 * k)
    readonly property int ch: Math.round(108 * k)
    Timer { interval: 1000; running: d.visible; repeat: true; onTriggered: { const n = new Date(); if (n.getMinutes() !== d.now.getMinutes()) d.now = n } }

    property string hot
    property var picked: []          // paths
    property string editing
    focus: true
    Lift { id: lifter }
    Browser {
        id: b
        Component.onCompleted: go(Desk.home + "/Desktop")
        onProblemChanged: if (problem) Shell.notify("info", "Desktop", problem)
        onMade: path => d.picked = [path]
        onMeasured: (paths, about) => { if (facts.paths.join() === paths.join()) facts.about = about }
    }
    // Where every icon sits, as column and row. Anything without a place takes the first free one, top to bottom.
    property var spots: { try { return JSON.parse(Desk.load("deskSpots", "{}")) } catch (e) { return {} } }
    readonly property int edge: Shell.dockLeft ? 104 : 20
    readonly property int across: Math.max(1, Math.floor((width - edge - 20) / cw))
    readonly property int down: Math.max(1, Math.floor((height - 70 - (Pref.deskTrash ? 230 : 110)) / ch))
    readonly property var cells: {
        const taken = {}, out = {}
        for (const f of Files.items) { const s = spots[f.name]; if (Array.isArray(s) && s[0] >= 0 && s[1] >= 0 && s[0] < across && s[1] < down + 1 && !taken[s]) { taken[s] = true; out[f.name] = s } }
        let n = 0
        for (const f of Files.items) { if (out[f.name]) continue; let s; do { s = [Math.floor(n / down), n % down]; n++ } while (taken[s] && n < 2000); taken[s] = true; out[f.name] = s }
        return out
    }
    function place(names, col, row) {      // a group keeps its shape
        const next = {}, first = cells[names[0]] ?? [0, 0], moving = names.filter(n => cells[n])
        for (const n in cells) if (!moving.includes(n)) next[n] = cells[n]
        const used = Object.values(next).map(String)
        for (const n of moving) {
            let c = Math.max(0, Math.min(across - 1, cells[n][0] - first[0] + col)), r = Math.max(0, Math.min(down - 1, cells[n][1] - first[1] + row))
            for (let i = 0; used.includes([c, r].join()) && i < 400; i++) { r++; if (r >= down) { r = 0; c = (c + 1) % across } }
            next[n] = [c, r]; used.push([c, r].join())
        }
        spots = next; Desk.save("deskSpots", JSON.stringify(next))
    }
    function tidyUp() { spots = ({}); Desk.save("deskSpots", "{}") }
    function open(path) { const f = Files.items.find(i => i.path === path); if (f) Shell.openFile(f.path, f.kind) }
    function choices() {
        const n = picked.length, one = n === 1 ? Files.items.find(i => i.path === picked[0]) : null
        if (!n) return [{ name: "New folder", icon: "files", go: () => { const m = Files.newFolder(); if (m) { picked = [Desk.home + "/Desktop/" + m]; editing = m } } }, { name: "New text file", icon: "lines", go: () => { const p = b.newText(); if (p) { picked = [p]; editing = p.split("/").pop() } } }, { line: true },
            { name: "Paste", icon: "clipboard", off: !b.canPaste, go: () => b.paste() }, { name: "Undo", icon: "back", off: !b.canUndo, go: () => b.undo() }, { name: "Tidy up the icons", icon: "grid", go: tidyUp }, { line: true },
            { name: "Change background", icon: "paint", go: () => Shell.open("settings", "wall") }, { name: "Edit widgets", icon: "sliders", go: () => Shell.pane = "widgets" }, { name: "Screen settings", icon: "screen", go: () => Shell.open("settings", "screen") }, { line: true },
            { name: "Open in Files", icon: "files", go: () => Shell.openFile(Desk.home + "/Desktop", "folder") }]
        return [one ? { name: "Open", icon: "up", go: () => d.open(one.path) } : null,
            one?.kind === "picture" && Shell.useWall ? { name: "Set as background", icon: "picture", go: () => Shell.useWall(one.path) } : null, { line: true },
            { name: "Cut", go: () => b.hold(picked, true) }, { name: "Copy", go: () => b.hold(picked, false) }, { name: "Duplicate", go: () => b.duplicate(picked) }, { line: true },
            one?.kind !== "zip" ? { name: "Make a ZIP", icon: "zip", go: () => b.pack(picked, "") } : null, one ? { name: "Rename", go: () => editing = one.name } : null,
            one?.kind === "app" && Shell.docked.includes(Files.appAt(one.path)) ? null : { name: one?.kind === "app" ? "Add to dock" : "Keep in the dock", icon: "dock", go: () => Shell.pin(picked) }, { name: "Get info", icon: "info", go: () => facts.show(picked) }, { line: true }, { name: "Move to Trash", icon: "trash", go: () => Shell.bin(picked) }]
    }
    Keys.onPressed: e => {
        if (editing) return
        const c = e.modifiers & Qt.ControlModifier, all = Files.items.map(i => i.path)
        e.accepted = true
        if (e.key === Qt.Key_Delete) Shell.bin(picked)
        else if (e.key === Qt.Key_F2 && picked.length === 1) editing = picked[0].split("/").pop()
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) picked.forEach(open)
        else if (c && e.key === Qt.Key_A) picked = all
        else if (c && e.key === Qt.Key_C) b.hold(picked, false)
        else if (c && e.key === Qt.Key_X) b.hold(picked, true)
        else if (c && e.key === Qt.Key_V) b.paste()
        else if (c && e.key === Qt.Key_Z) b.undo()
        else if ([Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].includes(e.key) && all.length) {
            const at = cells[picked[0]?.split("/").pop()] ?? [0, -1], dx = e.key === Qt.Key_Left ? -1 : e.key === Qt.Key_Right ? 1 : 0, dy = e.key === Qt.Key_Up ? -1 : e.key === Qt.Key_Down ? 1 : 0
            const near = Files.items.filter(f => { const s = cells[f.name]; return dx ? (s[0] - at[0]) * dx > 0 : (s[0] === at[0] && (s[1] - at[1]) * dy > 0) }).sort((x, y) => { const p = cells[x.name], q = cells[y.name]; return (Math.abs(p[0] - at[0]) * 3 + Math.abs(p[1] - at[1])) - (Math.abs(q[0] - at[0]) * 3 + Math.abs(q[1] - at[1])) })
            if (near.length) picked = [near[0].path]
        }
        else e.accepted = false
    }
    Spot {
        id: ground
        quietly: true
        property point at
        onPositionChanged: e => at = Qt.point(e.x, e.y)
        onEntered: e => at = Qt.point(e.x, e.y)
        act: (files, ours) => {
            const paths = Files.locals(files), col = Math.floor((at.x - d.edge) / d.cw), row = Math.floor((at.y - 70) / d.ch), here = Desk.home + "/Desktop/"
            if (ours && paths.length && paths.every(p => p.slice(0, p.lastIndexOf("/") + 1) === here) && !Desk.ctrl()) d.place(paths.map(p => p.slice(here.length)), Math.max(0, col), Math.max(0, row))
            else Shell.land(files, Desk.home + "/Desktop", ours)
        }
    }
    TapHandler { onTapped: { d.forceActiveFocus(); if (d.hot) return; Shell.pane = ""; d.picked = []; d.editing = "" } }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: { d.forceActiveFocus(); if (!d.hot) { d.picked = []; menu.show(d.choices(), point.position) } } }
    DragHandler {
        id: band
        target: null; property var kept: []; property bool real: false
        onActiveChanged: { real = active && !d.hot; if (real) { kept = centroid.modifiers & Qt.ControlModifier ? d.picked : []; d.forceActiveFocus() } }
        onCentroidChanged: {
            if (!active || !real) return
            const p = centroid.position, q = centroid.pressPosition, x0 = Math.min(p.x, q.x) - d.edge, x1 = Math.max(p.x, q.x) - d.edge, y0 = Math.min(p.y, q.y) - 70, y1 = Math.max(p.y, q.y) - 70
            if (Pref.deskFiles) d.picked = kept.concat(Files.items.filter(f => { const s = d.cells[f.name]; return !kept.includes(f.path) && (s[0] + .87) * d.cw > x0 && (s[0] + .06) * d.cw < x1 && (s[1] + .87) * d.ch > y0 && (s[1] + .06) * d.ch < y1 }).map(f => f.path))
        }
    }
    Rectangle {
        visible: band.active && band.real; z: 40; color: Qt.alpha(Theme.on, .18); border.color: Theme.on; radius: 3
        x: Math.min(band.centroid.position.x, band.centroid.pressPosition.x); y: Math.min(band.centroid.position.y, band.centroid.pressPosition.y)
        width: Math.abs(band.centroid.position.x - band.centroid.pressPosition.x); height: Math.abs(band.centroid.position.y - band.centroid.pressPosition.y)
    }

    readonly property var stack: {
        let y = 78, out = {}
        const tall = { perf: Sys.hasGpu ? 160 : 122, export: 72 + (Cards.busy ? 26 : 0) + (Shell.mover.busy ? (Cards.busy ? 44 : 18) : 0), cal: 296 + (d.soon.length ? d.soon.length * 42 - 10 : 22), clock: 92, notes: 150 }
        for (const k of ["perf", "export", "cal", "clock", "notes"]) if (Shell.widgets.includes(k)) { out[k] = y; y += tall[k] * Pref.widgetSize / 100 + 14 }
        return out
    }
    readonly property var soon: Session.signedIn ? HubData.coming.slice(0, 3) : []
    Timer { interval: 1800000; running: Session.signedIn && Shell.widgets.includes("cal"); repeat: true; onTriggered: HubData.load() }
    component Head: T { font.weight: Font.DemiBold }

    Widget {
        key: "perf"; visible: Shell.widgets.includes(key); homeX: d.side; homeY: d.stack.perf ?? 78; gap: 12
        Head { text: "Performance" }
        component Meter: Item {
            property string name; property var trail; property string value
            width: parent.width; height: 26
            T { text: parent.name; quiet: true; anchors.verticalCenter: parent.verticalCenter }
            Trail { x: 82; width: parent.width - 142; height: 24; points: parent.trail; anchors.verticalCenter: parent.verticalCenter }
            T { text: parent.value; font.weight: Font.Medium; anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
        }
        Meter { name: "Processor"; trail: Sys.cpuTrail; value: Math.round(Sys.cpu * 100) + "%" }
        Meter { visible: Sys.hasGpu; name: "Graphics"; trail: Sys.gpuTrail; value: Math.round(Sys.gpu * 100) + "%" }
        Meter { name: "Memory"; trail: Sys.memTrail; value: Sys.memUsed.toFixed(1) + " GB" }
    }
    Widget {
        key: "export"; visible: Shell.widgets.includes(key); homeX: d.side; homeY: d.stack.export ?? 262; gap: 6
        Head { text: "Exports" }
        component Job: Item {
            property string name; property string file; property real part: -1; property var stop
            width: parent.width; height: part >= 0 ? 44 : 36
            T { text: parent.name; font.pixelSize: 13; font.weight: Font.Medium }
            T { y: 17; text: parent.file; quiet: true; font.pixelSize: 12; width: parent.width - 50; elide: Text.ElideMiddle }
            Press { label: "Stop"; anchors.right: parent.right; width: sw.implicitWidth; height: 18; onClicked: parent.stop(); T { id: sw; text: "Stop"; font.pixelSize: 13; font.underline: parent.hovered } }
            Rectangle { visible: parent.part >= 0; y: 38; width: parent.width; height: 4; radius: 2; color: Theme.fill2; Rectangle { height: 4; radius: 2; color: Theme.on; width: parent.width * Math.max(0, Math.min(1, parent.parent.part)) } }
        }
        Job { visible: Cards.busy; name: "Copying a camera card"; file: Cards.doing; part: Cards.part; stop: () => Cards.stop() }
        Job { visible: Shell.mover.busy; name: "Copying files"; file: Shell.mover.doing; stop: () => Shell.mover.stop() }
        T { quiet: true; text: "Nothing is exporting."; font.pixelSize: 13; visible: !Cards.busy && !Shell.mover.busy }
    }
    Widget {
        id: cal
        key: "cal"; visible: Shell.widgets.includes(key); homeX: d.side; homeY: d.stack.cal ?? 364; gap: 10
        readonly property int lead: (new Date(d.now.getFullYear(), d.now.getMonth(), 1).getDay() - (Pref.weekMonday ? 1 : 0) + 7) % 7
        readonly property int days: new Date(d.now.getFullYear(), d.now.getMonth() + 1, 0).getDate()
        Head { text: Qt.formatDate(d.now, "MMMM yyyy") }
        Grid {
            columns: 7; rowSpacing: 3
            Repeater { model: Pref.weekMonday ? ["M", "T", "W", "T", "F", "S", "S"] : ["S", "M", "T", "W", "T", "F", "S"]; T { required property string modelData; width: 33; height: 22; text: modelData; quiet: true; font.pixelSize: 13; horizontalAlignment: Text.AlignHCenter } }
            Repeater {
                model: cal.lead + cal.days
                Item {
                    required property int index
                    readonly property int day: index - cal.lead + 1
                    readonly property bool today: day === d.now.getDate()
                    width: 33; height: 26
                    Rectangle { visible: parent.today; anchors.fill: parent; anchors.leftMargin: 1; anchors.rightMargin: 1; radius: 7; color: Theme.on }
                    Rectangle { visible: parent.day > 0 && !parent.today && d.soon.some(c => { const t = new Date(c.at); return c.at && t.getDate() === parent.day && t.getMonth() === d.now.getMonth() }); width: 4; height: 4; radius: 2; color: Theme.on; y: 22; anchors.horizontalCenter: parent.horizontalCenter }
                    T { anchors.centerIn: parent; text: parent.day > 0 ? parent.day : ""; font.pixelSize: 13; font.weight: parent.today ? Font.DemiBold : Font.Normal; color: parent.today ? Theme.pickInk : Theme.ink }
                }
            }
        }
        Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
        T { visible: d.soon.length === 0; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap; text: !Session.signedIn ? "Sign in to BMC+ to see premieres and lives here." : !HubData.ready ? "Looking for premieres and lives…" : "No premieres or lives are planned." }
        Repeater {
            model: d.soon
            Press {
                required property var modelData
                width: cal.width - 32; height: 32; radius: 7; label: modelData.kind + ", " + modelData.name; onClicked: Shell.open("hub")
                Rectangle { width: 3; height: 26; radius: 2; y: 3; color: modelData.on ? "#ff3448" : Theme.on }
                T { x: 11; text: modelData.name; font.pixelSize: 13; font.weight: Font.Medium; width: parent.width - 12; elide: Text.ElideRight }
                T { x: 11; y: 16; quiet: true; font.pixelSize: 12; text: modelData.kind + ", " + (modelData.on ? "on now" : modelData.at ? Words.when(modelData.at, d.now.getTime(), Shell.clock24) : "no time yet"); width: parent.width - 12; elide: Text.ElideRight }
            }
        }
    }
    Widget {
        key: "clock"; visible: Shell.widgets.includes(key); homeX: d.side; homeY: d.stack.clock ?? 690; gap: 2
        T { text: Qt.formatTime(d.now, Shell.clock24 ? "HH:mm" : "h:mm AP"); font.pixelSize: 34; font.weight: Font.Medium; font.letterSpacing: -1 }
        T { quiet: true; font.pixelSize: 13; text: Qt.formatDate(d.now, "dddd, MMMM d") }
    }
    Widget {
        key: "notes"; visible: Shell.widgets.includes(key); homeX: d.side; homeY: d.stack.notes ?? 690; gap: 8
        Head { text: "Notes" }
        TextEdit {
            width: parent.width; height: Math.max(78, implicitHeight); wrapMode: TextEdit.Wrap; color: Theme.ink; font.family: "Geist"; font.pixelSize: 14
            text: Shell.note; onTextChanged: Shell.note = text; selectByMouse: true; selectionColor: "#2168eb"
            Accessible.name: "Notes"
            T { visible: !parent.text && !parent.activeFocus; quiet: true; text: "Click to write" }
        }
    }

    // Files and folders.
    Repeater {
        model: Pref.deskFiles ? Files.items : []
        Item {
            id: it
            required property var modelData
            readonly property bool on: d.picked.includes(modelData.path)
            readonly property var spot: d.cells[modelData.name] ?? [0, 0]
            x: d.edge + spot[0] * d.cw; y: 70 + spot[1] * d.ch; width: 96; height: 100; scale: d.k; transformOrigin: Item.TopLeft
            Accessible.role: Accessible.ListItem; Accessible.name: Shell.shown(modelData.name)
            Rectangle { anchors.fill: parent; radius: 10; color: it.on ? Qt.rgba(.13, .41, .92, .45) : hov.hovered ? Qt.rgba(1, 1, 1, .1) : "transparent" }
            HoverHandler { id: hov; onHoveredChanged: if (hovered) d.hot = it.modelData.name; else if (d.hot === it.modelData.name) d.hot = "" }
            Spot { enabled: it.modelData.folder && !it.on; to: it.modelData.path }
            DragHandler { target: null; onActiveChanged: if (active && !d.editing) { if (!it.on) d.picked = [it.modelData.path]; lifter.start(it, centroid.pressPosition, [it.modelData.path].concat(d.picked.filter(p => p !== it.modelData.path))) } }
            Component.onDestruction: if (d.hot === it.modelData.name) d.hot = ""
            TapHandler { onTapped: { d.forceActiveFocus(); d.picked = point.modifiers & Qt.ControlModifier ? Shell.flip(d.picked, it.modelData.path) : [it.modelData.path] } onDoubleTapped: Shell.openFile(it.modelData.path, it.modelData.kind) }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { d.forceActiveFocus(); if (!it.on) d.picked = [it.modelData.path]; const p = it.mapToItem(d, point.position.x, point.position.y); menu.show(d.choices(), p) } }
            FileFace { opacity: b.cut.includes(it.modelData.path) ? .45 : 1; kind: it.modelData.kind; path: it.modelData.path; name: it.modelData.name; y: 4; anchors.horizontalCenter: parent.horizontalCenter }
            T {
                visible: d.editing !== it.modelData.name
                anchors { top: parent.top; topMargin: 64; left: parent.left; right: parent.right; margins: 4 }
                text: Shell.shown(it.modelData.name); horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                color: Shell.wall === "ice" ? "#0a1c3a" : "white"; style: Shell.wall === "own" || Shell.wall === "plain" ? Text.Outline : Text.Normal; styleColor: "#80000000"; font.pixelSize: 13
            }
            Rectangle {
                visible: d.editing === it.modelData.name
                y: 64; width: parent.width; height: 26; radius: 5; color: Theme.solid; border.color: "#6ea8ff"; border.width: 2
                TextInput {
                    anchors { fill: parent; margins: 5 } color: Theme.ink; font.family: "Geist"; font.pixelSize: 13; clip: true; selectByMouse: true
                    Accessible.name: "New name"
                    function begin() { if (!visible) return; text = Shell.shown(it.modelData.name); forceActiveFocus(); const dot = it.modelData.kind === "app" ? 0 : text.lastIndexOf("."); dot > 0 && !it.modelData.folder ? select(0, dot) : selectAll() }
                    onVisibleChanged: begin()
                    Component.onCompleted: begin()
                    onEditingFinished: {
                        if (d.editing !== it.modelData.name) return
                        d.editing = ""
                        const s = d.cells[it.modelData.name], problem = b.rename(it.modelData.path, text)
                        if (problem) Shell.notify("info", "That name didn’t work", problem)
                        else { const n = Object.assign({}, d.spots); delete n[it.modelData.name]; n[text.trim() + (it.modelData.kind === "app" && !text.trim().endsWith(".shortcut") ? ".shortcut" : "")] = s; d.spots = n; Desk.save("deskSpots", JSON.stringify(n)) }
                        d.forceActiveFocus()
                    }
                    Keys.onEscapePressed: { d.editing = ""; d.forceActiveFocus() }
                }
            }
        }
    }

    Press {
        id: bin
        visible: Pref.deskTrash
        label: Files.trashed.length ? "Trash, " + Files.trashed.length + " inside" : "Trash, empty"
        x: Shell.dockLeft ? 104 : 20; y: d.height - 196; width: 92; height: 98; radius: 10
        onClicked: Shell.open("trash")
        Rectangle { anchors.fill: parent; radius: 10; color: Qt.rgba(1, 1, 1, bin.hovered ? .1 : 0) }
        Spot { act: files => Shell.bin(Files.locals(files)) }
        AppIcon { app: "trash"; bare: true; size: 64; anchors.horizontalCenter: parent.horizontalCenter; y: 6 }
        T { text: "Trash"; color: Shell.wall === "ice" ? "#0a1c3a" : "white"; style: Shell.wall === "own" || Shell.wall === "plain" ? Text.Outline : Text.Normal; styleColor: "#80000000"; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 6 } }
    }

    TapHandler { parent: bin; acceptedButtons: Qt.RightButton; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: menu.show([{ name: "Open the trash", icon: "up", go: () => Shell.open("trash") }], bin.mapToItem(d, point.position.x, point.position.y)) }
    HoverHandler { parent: bin; onHoveredChanged: d.hot = hovered ? "|trash" : d.hot === "|trash" ? "" : d.hot }
    FileFacts { id: facts; onWanted: paths => b.measure(paths) }
    Pop { id: menu; whole: true }
}
