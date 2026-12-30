import QtQuick
import BMC.System
// Files: folders on this laptop and on drives you plug in.
FocusScope {
    id: a
    readonly property string title: b.title
    readonly property string folder: b.path
    function show(path) { sharedTrash = false; b.go(path); if (Shell.zipWaiting) { zipAsk.file = Shell.zipWaiting; Shell.zipWaiting = ""; zipAsk.packing = []; zipAsk.wrong = false; zipAsk.shown = true } }
    property var picked: []
    property string anchor
    property string hot             // what the pointer is over
    property string editing
    property bool list: Desk.load("filesList", false)
    property var sure: []          // waiting for "delete for good?"
    focus: true
    onListChanged: Desk.save("filesList", list)
    readonly property bool away: b.path !== home && !b.path.startsWith(home + "/")
    readonly property bool shared: Shared.has(b.path)
    property bool sharedTrash: false
    readonly property string home: Desk.home

    Browser {
        id: b
        hidden: Desk.load("filesHidden", false)
        onMoved: { a.sharedTrash = false; a.picked = []; a.editing = ""; find.text = "" }
        onItemsChanged: { a.hot = ""; a.picked = a.picked.filter(p => b.items.some(i => i.path === p)) }
    }
    Connections { target: Shared; function onFolderChanged(folder) { b.touched(folder) } function onChanged() { if (a.shared && b.items.length === 0) b.touched("") } }
    Connections {
        target: b
        function onLocked(file, wrong) { zipAsk.file = file; zipAsk.packing = []; zipAsk.wrong = wrong; zipAsk.shown = true }
        function onMade(path) { if (path.slice(0, path.lastIndexOf("/")) === b.path) a.picked = [path]; else Shell.notify("files", path.split("/").pop(), "It’s in Downloads.", [{ name: "Show", go: () => Shell.reveal(path) }]) }
        function onMeasured(paths, about) { if (facts.paths.join() === paths.join()) facts.about = about }
    }
    function item(path) { return b.items.find(i => i.path === path) }
    function menuFor() {
        const one = picked.length === 1 ? item(picked[0]) : null, n = picked.length
        if (!n) return [{ name: "New folder", icon: "files", side: "Ctrl Shift N", go: fresh }, { name: "New text file", icon: "lines", go: () => { const p = b.newText(); if (p) { picked = [p]; editing = p } } }, { line: true },
            { name: "Paste", icon: "clipboard", side: "Ctrl V", off: !b.canPaste || b.busy, go: () => b.paste() }, { name: "Undo", icon: "back", side: "Ctrl Z", off: !b.canUndo, go: () => b.undo() }, { name: "Select all", side: "Ctrl A", go: () => picked = b.items.map(i => i.path) }, { line: true },
            { name: "Show hidden files", side: "Ctrl H", on: b.hidden, go: hide }, { name: "New window", icon: "window", side: "Ctrl N", go: () => Shell.fresh("files", b.path) }, { name: "Open Terminal here", icon: "lines", go: () => Shell.terminal(b.path) }, { line: true },
            { name: "Get info", icon: "info", go: () => facts.show([b.path]) }]
        return [one ? { name: "Open", icon: "up", side: "Enter", go: () => open(one) } : null,
            one?.folder ? { name: "Open in a new window", icon: "window", go: () => Shell.fresh("files", one.path) } : null,
            one?.kind === "zip" ? { name: "Take everything out", icon: "zip", go: () => b.unpack(one.path) } : null,
            one?.kind === "picture" && Shell.useWall ? { name: "Set as background", icon: "picture", go: () => Shell.useWall(one.path) } : null, { line: true },
            { name: "Cut", side: "Ctrl X", go: () => b.hold(picked, true) }, { name: "Copy", side: "Ctrl C", go: () => b.hold(picked, false) },
            one?.folder ? { name: "Paste into it", icon: "clipboard", off: !b.canPaste, go: () => { b.go(one.path); b.paste() } } : null,
            { name: "Duplicate", side: "Ctrl D", go: () => b.duplicate(picked) }, { line: true },
            { name: n > 1 ? "Make a ZIP of these " + n : "Make a ZIP", icon: "zip", go: () => b.pack(picked, "") },
            { name: "Make a locked ZIP", icon: "lock", go: () => { zipAsk.packing = picked; zipAsk.wrong = false; zipAsk.shown = true } }, { line: true },
            one && shared ? { name: Shared.mine.includes(one.path) ? "Stop keeping here" : "Keep on this laptop", icon: "down", go: () => Shared.keep(one.path, !Shared.mine.includes(one.path)) } : null,
            one && shared && Shared.on ? { name: Shared.both.includes(one.path) ? "Stop backing up" : "Back up on both laptops", icon: "laptop", go: () => Shared.backUp(one.path, !Shared.both.includes(one.path)) } : null, shared ? { line: true } : null,
            one ? { name: "Rename", side: "F2", go: rename } : null,
            { name: one?.kind === "app" ? "Add to dock" : "Keep in the dock", icon: "dock", go: () => Shell.pin(picked) },
            one?.folder ? { name: Shell.places.includes(one.path) ? "Remove from the sidebar" : "Add to the sidebar", icon: "plus", go: () => Shell.places = Shell.flip(Shell.places, one.path) } : null,
            { name: "Send to a phone", icon: "phone", go: () => Shell.sendToPhone(picked) },
            { name: "Get info", icon: "info", side: "Alt Enter", go: () => facts.show(picked) }, { line: true },
            { name: away ? "Delete" : shared ? "Move to shared trash" : "Move to Trash", icon: "trash", side: "Del", go: () => drop(picked) }]
    }
    function hide() { b.hidden = !b.hidden; Desk.save("filesHidden", b.hidden) }
    function open(item) { item.folder ? b.go(item.path) : item.kind === "zip" ? b.unpack(item.path) : Shell.openFile(item.path, item.kind) }
    function pick(item, mods) {
        if (mods & Qt.ShiftModifier && anchor) {
            const all = b.items.map(i => i.path), x = all.indexOf(anchor), y = all.indexOf(item.path)
            picked = all.slice(Math.min(x, y), Math.max(x, y) + 1)
        } else {
            picked = mods & Qt.ControlModifier ? Shell.flip(picked, item.path) : [item.path]
            anchor = item.path
        }
        grid.forceActiveFocus()
    }
    function drop(paths) {   // to the trash; other drives have none, so ask first
        if (!paths.length) return
        if (away) { sure = paths; return }
        Shell.bin(paths)
    }
    function lift(cell, item, at) {
        if (editing) return
        if (!picked.includes(item.path)) { picked = [item.path]; anchor = item.path }
        lifter.start(cell, at, picked)
    }
    Lift { id: lifter }
    function rename() { if (picked.length === 1) editing = picked[0] }
    function fresh() { const p = b.newFolder(); if (p) { picked = [p]; editing = p } }
    function step(n) {
        const all = b.items.map(i => i.path)
        if (!all.length) return
        const i = Math.max(0, Math.min(all.length - 1, (picked.length ? all.indexOf(picked[picked.length - 1]) : -1) + n))
        picked = [all[i]]; anchor = all[i]; (list ? rows : grid).positionViewAtIndex(i, GridView.Contain)
    }
    Keys.onPressed: e => {
        if (editing || find.activeFocus) return
        const c = e.modifiers & Qt.ControlModifier
        e.accepted = true
        if (c && e.key === Qt.Key_C) b.hold(picked, false)
        else if (c && e.key === Qt.Key_X) b.hold(picked, true)
        else if (c && e.key === Qt.Key_V) b.paste()
        else if (c && e.key === Qt.Key_A) picked = b.items.map(i => i.path)
        else if (c && e.key === Qt.Key_F) find.forceActiveFocus()
        else if (c && (e.modifiers & Qt.ShiftModifier) && e.key === Qt.Key_N) fresh()
        else if (c && e.key === Qt.Key_N) Shell.fresh("files", b.path)
        else if (c && e.key === Qt.Key_Z) b.undo()
        else if (c && e.key === Qt.Key_D) b.duplicate(picked)
        else if (c && e.key === Qt.Key_H) hide()
        else if (e.modifiers & Qt.AltModifier && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) facts.show(picked.length ? picked : [b.path])
        else if (e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && e.modifiers & Qt.ShiftModifier)) menu.show(menuFor())
        else if (e.key === Qt.Key_Delete) drop(picked)
        else if (e.key === Qt.Key_F2) rename()
        else if (e.key === Qt.Key_Backspace || (e.modifiers & Qt.AltModifier && e.key === Qt.Key_Left)) b.back()
        else if (e.modifiers & Qt.AltModifier && e.key === Qt.Key_Right) b.forward()
        else if (e.modifiers & Qt.AltModifier && e.key === Qt.Key_Up) b.up()
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { const it = b.items.find(i => i.path === picked[0]); if (it) open(it) }
        else if (e.key === Qt.Key_Right) step(1)
        else if (e.key === Qt.Key_Left) step(-1)
        else if (e.key === Qt.Key_Down) step(list ? 1 : grid.across)
        else if (e.key === Qt.Key_Up) step(list ? -1 : -grid.across)
        else if (e.key === Qt.Key_Escape) { picked = []; facts.shown = false; sure = [] }
        else e.accepted = false
    }

    component Tool: Press {
        property string icon
        property bool on: false
        width: 32; height: 32; opacity: enabled ? 1 : .35
        Rectangle { anchors.fill: parent; radius: 7; color: parent.on || parent.hovered ? Theme.fill2 : "transparent" }
        Glyph { name: parent.icon; size: 17; anchors.centerIn: parent }
    }

    // Top line
    Row {
        id: top
        x: 12; y: 10; spacing: 4; height: 36
        Tool { icon: "back"; label: "Back"; enabled: b.canBack; onClicked: b.back() }
        Tool { icon: "next"; label: "Forward"; enabled: b.canForward; onClicked: b.forward() }
        Tool { icon: "up"; label: "Up one folder"; enabled: b.canUp; onClicked: b.up() }
    }
    Rectangle {
        anchors { left: top.right; leftMargin: 8; right: findBox.left; rightMargin: 10 } y: 10; height: 34; radius: 8; color: Theme.fill; clip: true
        Row {
            x: Math.min(6, parent.width - width - 6); spacing: 0; anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: b.crumbs
                Row {
                    id: cr
                    required property var modelData
                    required property int index
                    Glyph { visible: cr.index > 0; name: "next"; size: 13; color: Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
                    Press {
                        label: cr.modelData.name; width: ct.implicitWidth + 14; height: 28; onClicked: b.go(cr.modelData.path)
                        Rectangle { anchors.fill: parent; radius: 6; color: parent.hovered ? Theme.fill2 : "transparent" }
                        Spot { radius: 6; to: cr.modelData.path }
                        T { id: ct; text: cr.modelData.name; anchors.centerIn: parent; font.weight: cr.index === b.crumbs.length - 1 ? Font.DemiBold : Font.Normal }
                    }
                }
            }
        }
    }
    Rectangle {
        id: findBox
        anchors { right: parent.right; rightMargin: 12 } y: 10; width: 210; height: 34; radius: 8; color: Theme.fill; border.width: find.activeFocus ? 2 : 0; border.color: Theme.focus
        Glyph { name: "search"; size: 15; x: 11; anchors.verticalCenter: parent.verticalCenter }
        TextInput {
            id: find
            anchors { fill: parent; leftMargin: 36; rightMargin: 10 } verticalAlignment: TextInput.AlignVCenter; clip: true; color: Theme.ink; font.family: "Geist"; font.pixelSize: 14; selectByMouse: true
            Accessible.name: "Search this folder"
            onTextEdited: wait.restart()
            Keys.onEscapePressed: { text = ""; b.search(""); grid.forceActiveFocus() }
            onAccepted: { wait.stop(); b.search(text); grid.forceActiveFocus() }
            Timer { id: wait; interval: 250; onTriggered: b.search(find.text) }
            T { visible: !find.text; text: "Search this folder"; quiet: true; anchors.verticalCenter: parent.verticalCenter }
        }
    }
    Rectangle { y: 54; width: parent.width; height: 1; color: Theme.fill2 }

    // Places
    Flickable {
        id: side
        y: 55; width: 186; height: parent.height - 55; contentHeight: places.implicitHeight + 24; clip: true
        Column {
            id: places
            x: 10; y: 12; width: parent.width - 20; spacing: 1
            component Place: Press {
                id: pl
                property string icon
                property bool here: false
                property string to
                property var act
                width: places.width; height: 34; ringInside: true
                Rectangle { anchors.fill: parent; radius: 7; color: pl.here ? Theme.on : pl.hovered ? Theme.fill2 : "transparent" }
                Spot { radius: 7; enabled: pl.to !== "" || pl.act !== undefined; to: pl.to; act: pl.act }
                Glyph { name: pl.icon; size: 16; x: 10; color: pl.here ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                T { x: 36; width: parent.width - 60; text: pl.label; elide: Text.ElideRight; font.weight: pl.here ? Font.DemiBold : Font.Normal; color: pl.here ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
            }
            Repeater {
                model: [["Home", "home", ""], ["Desktop", "desktop", "/Desktop"], ["Documents", "lines", "/Documents"], ["Downloads", "down", "/Downloads"], ["Music", "music", "/Music"], ["Pictures", "picture", "/Pictures"], ["Videos", "play", "/Videos"]]
                Place { required property var modelData; label: modelData[0]; icon: modelData[1]; here: !a.sharedTrash && b.path === a.home + modelData[2]; to: a.home + modelData[2]; onClicked: b.go(a.home + modelData[2]) }
            }
            Repeater {
                model: Shell.places
                Place { id: mine; required property string modelData; label: modelData.split("/").pop(); icon: "files"; here: b.path === modelData; to: modelData; onClicked: b.go(modelData)
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: menu.show([{ name: "Remove from the sidebar", icon: "close", go: () => Shell.places = Shell.places.filter(p => p !== mine.modelData) }]) } }
            }
            Place { label: "Trash"; icon: "trash"; act: files => Shell.bin(Files.locals(files)); onClicked: Shell.open("trash") }
            T { text: "Shared"; quiet: true; font.pixelSize: 13; topPadding: 14; leftPadding: 10; bottomPadding: 5 }
            Place {
                label: Shared.drive || "Shared drive"; icon: "plug"; to: Shared.on ? Shared.at : ""; here: a.shared && !a.sharedTrash; onClicked: { a.sharedTrash = false; b.go(Shared.at) }
                Rectangle { width: 8; height: 8; radius: 4; color: Shared.on ? Theme.good : "transparent"; border.width: Shared.on ? 0 : 1.5; border.color: Theme.quiet; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } }
                Accessible.description: Shared.on ? "On" : "Off"
            }
            Place { visible: Shared.on; label: "Shared trash"; icon: "trash"; here: a.sharedTrash; act: files => Shell.bin(Files.locals(files).filter(f => Shared.has(f))); onClicked: { a.sharedTrash = true; a.picked = [] } }
            T { visible: Drives.list.length > 0; text: "Drives"; quiet: true; font.pixelSize: 13; topPadding: 14; leftPadding: 10; bottomPadding: 5 }
            Repeater {
                model: Drives.list
                Item {
                    id: dr
                    required property var modelData
                    width: places.width; height: 34
                    Place { label: dr.modelData.name; icon: "usb"; to: dr.modelData.at; here: dr.modelData.at !== "" && b.path.startsWith(dr.modelData.at); onClicked: Drives.open(dr.modelData.id) }
                    Tool { visible: dr.modelData.at !== ""; icon: "eject"; label: "Eject " + dr.modelData.name; width: 26; height: 26; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter } onClicked: { if (b.path.startsWith(dr.modelData.at)) b.go(a.home); Drives.eject(dr.modelData.id) } }
                }
            }
        }
    }
    Rectangle { x: side.width; y: 55; width: 1; height: parent.height - 55; color: Theme.fill2 }

    Item {
        id: main
        visible: !a.sharedTrash && !(a.shared && b.items.length === 0 && !Shared.on)
        x: side.width + 1; y: 55; width: parent.width - x; height: parent.height - 55 - 36
        Spot { to: b.path; radius: 0; quietly: true }
        Row {
            x: 12; y: 10; spacing: 8
            Btn { label: "New folder"; icon: "plus"; onClicked: a.fresh() }
            Btn { visible: b.canPaste; label: "Paste"; enabled: !b.busy; onClicked: b.paste() }
        }
        Row {
            anchors { right: parent.right; rightMargin: 12 } y: 10; spacing: 4
            Chips { options: [{ id: "name", name: "Name" }, { id: "changed", name: "Date" }, { id: "size", name: "Size" }]; value: b.sort; onPicked: id => b.sort = id }
            Item { width: 6; height: 1 }
            Tool { icon: "grid"; label: "Icons"; on: !a.list; onClicked: a.list = false }
            Tool { icon: "lines"; label: "List"; on: a.list; onClicked: a.list = true }
        }
        TapHandler { onTapped: { if (a.hot) return; a.picked = []; grid.forceActiveFocus() } }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: { if (a.hot) return; a.picked = []; grid.forceActiveFocus(); menu.show(a.menuFor()) } }
        component Namer: Rectangle {
            property var item
            height: 26; radius: 5; color: Theme.solid; border.color: "#6ea8ff"; border.width: 2
            TextInput {
                anchors { fill: parent; margins: 5 } color: Theme.ink; font.family: "Geist"; font.pixelSize: 13; clip: true; selectByMouse: true
                Accessible.name: "New name"
                Component.onCompleted: { text = Shell.shown(parent.item.name); forceActiveFocus(); const dot = parent.item.kind === "app" ? 0 : text.lastIndexOf("."); dot > 0 && !parent.item.folder ? select(0, dot) : selectAll() }
                property bool done: false
                onEditingFinished: {
                    if (done) return
                    done = true
                    const why = b.rename(parent.item.path, text)
                    a.editing = ""; grid.forceActiveFocus()
                    if (why) Shell.notify("info", "That name didn’t work", why)
                }
                Keys.onEscapePressed: { done = true; a.editing = ""; grid.forceActiveFocus() }
            }
        }
        component Kept: Rectangle {   // a copy of this is kept on the laptop
            property string path
            readonly property var how: a.shared ? Shared.kept[path] : undefined
            visible: how !== undefined; width: 18; height: 18; radius: 9; color: Theme.solid; border.color: Theme.fill2
            Glyph { name: parent.how === "" ? "check" : "down"; size: 11; anchors.centerIn: parent }
            Accessible.role: Accessible.StaticText; Accessible.name: how || (Shared.both.includes(path) ? "Backed up on both laptops" : "Kept on this laptop")
        }
        component Touch: Item {
            property var item
            property alias over: hv.hovered
            anchors.fill: parent
            Spot { enabled: parent.item.folder; to: parent.item.path }
            DragHandler { target: null; onActiveChanged: if (active) a.lift(parent.parent, parent.item, centroid.pressPosition) }
            HoverHandler { id: hv; onHoveredChanged: if (hovered) a.hot = parent.item.path; else if (a.hot === parent.item.path) a.hot = "" }
            TapHandler { onTapped: { a.pick(parent.item, point.modifiers) } onDoubleTapped: a.open(parent.item) }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { if (!a.picked.includes(parent.item.path)) a.picked = [parent.item.path]; grid.forceActiveFocus(); menu.show(a.menuFor()) } }
        }
        GridView {
            id: grid
            readonly property int across: Math.max(1, Math.floor(width / cellWidth))
            visible: !a.list; anchors { fill: parent; topMargin: 52; leftMargin: 10; rightMargin: 4 } clip: true; focus: true; acceptedButtons: Qt.NoButton
            cellWidth: 116; cellHeight: 122; model: b.items; reuseItems: true
            delegate: Item {
                id: cell
                required property var modelData
                readonly property bool on: a.picked.includes(modelData.path)
                width: 116; height: 122
                Accessible.role: Accessible.ListItem; Accessible.name: Shell.shown(modelData.name)
                Rectangle { anchors { fill: parent; margins: 3 } radius: 10; color: cell.on ? Qt.alpha(Theme.on, .4) : to.over ? Theme.fill2 : "transparent" }
                Touch { id: to; item: cell.modelData }
                FileFace { opacity: b.cut.includes(cell.modelData.path) ? .45 : 1; size: 60; y: 10; kind: cell.modelData.kind; path: cell.modelData.path; name: cell.modelData.name; anchors.horizontalCenter: parent.horizontalCenter }
                Kept { path: cell.modelData.path; x: 74; y: 50 }
                T { visible: a.editing !== cell.modelData.path; y: 76; x: 7; width: parent.width - 14; text: Shell.shown(cell.modelData.name); horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; font.pixelSize: 13 }
                Loader { active: a.editing === cell.modelData.path; x: 5; y: 76; width: parent.width - 10; sourceComponent: Namer { width: 106; item: cell.modelData } }
            }
        }
        ListView {
            id: rows
            visible: a.list; anchors { fill: parent; topMargin: 52; leftMargin: 10; rightMargin: 10 } clip: true; model: b.items; reuseItems: true; acceptedButtons: Qt.NoButton
            delegate: Item {
                id: row
                required property var modelData
                readonly property bool on: a.picked.includes(modelData.path)
                width: ListView.view.width; height: 38
                Accessible.role: Accessible.ListItem; Accessible.name: Shell.shown(modelData.name)
                Rectangle { anchors.fill: parent; radius: 7; color: row.on ? Qt.alpha(Theme.on, .4) : rt.over ? Theme.fill2 : "transparent" }
                Touch { id: rt; item: row.modelData }
                FileFace { opacity: b.cut.includes(row.modelData.path) ? .45 : 1; size: 26; x: 6; kind: row.modelData.kind; path: row.modelData.path; anchors.verticalCenter: parent.verticalCenter }
                Kept { path: row.modelData.path; x: 26; y: 18 }
                T { visible: a.editing !== row.modelData.path; x: 48; width: parent.width - 300; text: Shell.shown(row.modelData.name); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                Loader { active: a.editing === row.modelData.path; x: 44; y: 6; sourceComponent: Namer { width: 260; item: row.modelData } }
                T { text: row.modelData.changed; quiet: true; font.pixelSize: 13; anchors { right: parent.right; rightMargin: 96; verticalCenter: parent.verticalCenter } }
                T { text: row.modelData.size; quiet: true; font.pixelSize: 13; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } }
            }
        }
        T { visible: b.items.length === 0; quiet: true; anchors.centerIn: parent; text: b.looking ? "Looking…" : b.query ? "Nothing here matches “" + b.query + "”." : "This folder is empty." }

        // Dragging over empty room picks everything the box touches.
        DragHandler {
            id: band
            target: null; acceptedButtons: Qt.LeftButton; grabPermissions: PointerHandler.CanTakeOverFromAnything
            property point from
            property var kept: []
            property bool real: false
            onActiveChanged: { if (active) { real = !a.hot && centroid.pressPosition.y > 52; from = Qt.point(centroid.pressPosition.x, centroid.pressPosition.y + main.scrolled); kept = centroid.modifiers & Qt.ControlModifier ? a.picked : [] } else real = false }
            onCentroidChanged: if (active && real) main.sweep()
        }
        readonly property real scrolled: a.list ? rows.contentY : grid.contentY
        function sweep() {
            const p = band.centroid.position, x0 = Math.min(band.from.x, p.x) - 10, x1 = Math.max(band.from.x, p.x) - 10, y0 = Math.min(band.from.y, p.y + scrolled) - 52, y1 = Math.max(band.from.y, p.y + scrolled) - 52
            const cw = a.list ? rows.width : grid.cellWidth, ch = a.list ? 38 : grid.cellHeight, across = a.list ? 1 : grid.across, out = band.kept.slice()
            for (let r = Math.max(0, Math.floor(y0 / ch)); r <= Math.floor(y1 / ch); r++) for (let c = 0; c < across; c++)
                if ((c + 1) * cw - 8 > x0 && c * cw + 8 < x1 && (r + 1) * ch - 6 > y0 && r * ch + 6 < y1) { const it = b.items[r * across + c]; if (it && !out.includes(it.path)) out.push(it.path) }
            a.picked = out
        }
        Rectangle {
            visible: band.active && band.real; z: 9; color: Qt.alpha(Theme.on, .18); border.color: Theme.on; radius: 3
            x: Math.min(band.from.x, band.centroid.position.x); y: Math.max(52, Math.min(band.from.y - main.scrolled, band.centroid.position.y))
            width: Math.abs(band.from.x - band.centroid.position.x); height: Math.abs(Math.max(52, band.from.y - main.scrolled) - Math.max(52, band.centroid.position.y))
        }
        Pop { id: menu }
    }
    Glass {   // the home PC has a different drive now, and this laptop still holds copies from the old one
        visible: a.shared && Shared.on && Shared.lost !== "" && !a.sharedTrash
        x: main.x + 14; width: main.width - 28; y: main.y + main.height - height - 12; height: lost.implicitHeight + 28; radius: 12; tint: Theme.solid; z: 10
        Column {
            id: lost
            x: 16; y: 14; width: parent.width - 32; spacing: 10
            T { width: parent.width; wrapMode: Text.WordWrap; font.weight: Font.Medium; text: "This is a new shared drive. This laptop still has " + Shared.lost + " of copies from the old one." }
            Row {
                spacing: 8
                Btn { main: true; enabled: !Shared.restoring; label: Shared.restoring ? "Putting them back…" : "Put them on this drive"; onClicked: Shared.restore(true) }
                Btn { visible: !Shared.restoring; label: sure ? "Delete the copies for good" : "Delete the copies"; property bool sure: false; onClicked: { if (sure) Shared.restore(false); sure = !sure } }
            }
        }
    }
    SharedTrash { visible: a.sharedTrash; x: main.x; y: main.y; width: main.width; height: main.height }
    SharedLink { visible: !main.visible && !a.sharedTrash; x: main.x; y: main.y; width: main.width; height: main.height }
    Item {
        x: side.width + 1; width: parent.width - x; height: 36; anchors.bottom: parent.bottom
        Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
        Row {
            x: 14; spacing: 18; anchors.verticalCenter: parent.verticalCenter
            T { text: a.picked.length ? a.picked.length + " selected" : b.items.length + (b.items.length === 1 ? " item" : " items"); quiet: true; font.pixelSize: 13 }
            T { visible: b.looking && b.query !== ""; text: "Still looking…"; quiet: true; font.pixelSize: 13 }
            T { visible: text !== ""; text: a.shared ? Shared.room : b.room; quiet: true; font.pixelSize: 13 }
            T { visible: a.shared && a.picked.length === 1 && !!text; quiet: true; font.pixelSize: 13; text: Shared.kept[a.picked[0]] ?? "" }
            T { visible: a.shared && (Shared.on || b.items.length > 0); quiet: true; font.pixelSize: 13; text: Shared.state === "unplugged" ? "The drive isn’t plugged in at home. Files kept on this laptop still open." : !Shared.on ? "The drive is off. Files kept on this laptop still open." : Shared.others.length ? Shared.others.join(", ") + (Shared.others.length === 1 ? " is on" : " are on") : "Only you are on" }
            T { visible: b.problem; text: b.problem; color: Theme.error; font.pixelSize: 13 }
        }
        Row {
            readonly property var worker: b.busy ? b : Shell.mover
            visible: worker.busy; spacing: 10; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            T { text: parent.worker.doing; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
            Btn { label: "Stop"; height: 26; onClicked: parent.worker.stop() }
        }
    }
    FileFacts { id: facts; onWanted: paths => b.measure(paths) }
    ZipAsk { id: zipAsk; onAnswered: word => { packing.length ? b.pack(packing, word) : b.unpack(file, word); grid.forceActiveFocus() } }
    Ask {
        shown: a.sure.length > 0; title: a.sure.length === 1 ? "Delete “" + a.sure[0].split("/").pop() + "”?" : "Delete " + a.sure.length + " items?"
        body: "This drive has no trash, so it can’t be undone."; yes: "Delete"
        onAnswered: ok => { if (ok) b.remove(a.sure); a.sure = []; grid.forceActiveFocus() }
    }
}
