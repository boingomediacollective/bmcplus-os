import QtQuick
import BMC.System
// Files: folders on this laptop and on drives you plug in.
FocusScope {
    id: a
    readonly property string title: b.title
    function show(path) { sharedTrash = false; b.go(path) }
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
        onMoved: { a.sharedTrash = false; a.picked = []; a.editing = ""; find.text = "" }
        onItemsChanged: { a.hot = ""; a.picked = a.picked.filter(p => b.items.some(i => i.path === p)) }
    }
    Connections { target: Shared; function onFolderChanged(folder) { b.touched(folder) } function onChanged() { if (a.shared && b.items.length === 0) b.touched("") } }
    function open(item) { item.folder ? b.go(item.path) : Shell.openFile(item.path, item.kind) }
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
        menu.visible = false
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
        else if (e.key === Qt.Key_Escape) { picked = []; menu.visible = false; sure = [] }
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
        TapHandler { onTapped: { if (a.hot) return; a.picked = []; menu.visible = false; grid.forceActiveFocus() } }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: e => { if (a.hot) return; a.picked = []; menu.show(e.position.x, e.position.y) } }
        component Namer: Rectangle {
            property var item
            height: 26; radius: 5; color: Theme.solid; border.color: "#6ea8ff"; border.width: 2
            TextInput {
                anchors { fill: parent; margins: 5 } color: Theme.ink; font.family: "Geist"; font.pixelSize: 13; clip: true; selectByMouse: true
                Accessible.name: "New name"
                Component.onCompleted: { text = parent.item.name; forceActiveFocus(); const dot = text.lastIndexOf("."); dot > 0 && !parent.item.folder ? select(0, dot) : selectAll() }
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
            TapHandler { onTapped: { menu.visible = false; a.pick(parent.item, point.modifiers) } onDoubleTapped: a.open(parent.item) }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: e => { if (!a.picked.includes(parent.item.path)) a.picked = [parent.item.path]; const p = parent.mapToItem(main, e.position.x, e.position.y); menu.show(p.x, p.y) } }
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
                Accessible.role: Accessible.ListItem; Accessible.name: modelData.name
                Rectangle { anchors { fill: parent; margins: 3 } radius: 10; color: cell.on ? Qt.alpha(Theme.on, .4) : to.over ? Theme.fill2 : "transparent" }
                Touch { id: to; item: cell.modelData }
                FileFace { size: 60; y: 10; kind: cell.modelData.kind; path: cell.modelData.path; name: cell.modelData.name; anchors.horizontalCenter: parent.horizontalCenter }
                Kept { path: cell.modelData.path; x: 74; y: 50 }
                T { visible: a.editing !== cell.modelData.path; y: 76; x: 7; width: parent.width - 14; text: cell.modelData.name; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; font.pixelSize: 13 }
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
                Accessible.role: Accessible.ListItem; Accessible.name: modelData.name
                Rectangle { anchors.fill: parent; radius: 7; color: row.on ? Qt.alpha(Theme.on, .4) : rt.over ? Theme.fill2 : "transparent" }
                Touch { id: rt; item: row.modelData }
                FileFace { size: 26; x: 6; kind: row.modelData.kind; path: row.modelData.path; anchors.verticalCenter: parent.verticalCenter }
                Kept { path: row.modelData.path; x: 26; y: 18 }
                T { visible: a.editing !== row.modelData.path; x: 48; width: parent.width - 300; text: row.modelData.name; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                Loader { active: a.editing === row.modelData.path; x: 44; y: 6; sourceComponent: Namer { width: 260; item: row.modelData } }
                T { text: row.modelData.changed; quiet: true; font.pixelSize: 13; anchors { right: parent.right; rightMargin: 96; verticalCenter: parent.verticalCenter } }
                T { text: row.modelData.size; quiet: true; font.pixelSize: 13; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } }
            }
        }
        T { visible: b.items.length === 0 && !b.looking; quiet: true; anchors.centerIn: parent; text: b.query ? "Nothing here matches “" + b.query + "”." : "This folder is empty." }

        Glass {
            id: menu
            visible: false; tint: Theme.solid; width: a.shared ? 236 : 200; height: mc.implicitHeight + 12; radius: 11; z: 20
            function show(x_, y_) { visible = true; x = Math.min(x_, main.width - width - 6); y = Math.max(4, Math.min(y_, main.height - height - 6)) }
            readonly property bool any: a.picked.length > 0
            Column {
                id: mc
                x: 6; y: 6; width: parent.width - 12
                component Do: MenuLine { onClicked: menu.visible = false }
                Do { visible: a.picked.length === 1; label: "Open"; side: "Enter"; onClicked: a.open(b.items.find(i => i.path === a.picked[0])) }
                Do { visible: menu.any; label: "Cut"; side: "Ctrl X"; onClicked: b.hold(a.picked, true) }
                Do { visible: menu.any; label: "Copy"; side: "Ctrl C"; onClicked: b.hold(a.picked, false) }
                Do { visible: !menu.any; label: "New folder"; onClicked: a.fresh() }
                Do { visible: b.canPaste; label: "Paste"; side: "Ctrl V"; onClicked: b.paste() }
                Do { visible: a.picked.length === 1; label: "Rename"; side: "F2"; onClicked: a.rename() }
                Do { visible: menu.any; label: a.away ? "Delete" : a.shared ? "Move to shared trash" : "Move to Trash"; side: "Del"; onClicked: a.drop(a.picked) }
                Do { visible: a.shared && a.picked.length === 1; label: Shared.mine.includes(a.picked[0]) ? "Stop keeping here" : "Keep on this laptop"; onClicked: Shared.keep(a.picked[0], !Shared.mine.includes(a.picked[0])) }
                Do { visible: a.shared && Shared.on && a.picked.length === 1; label: Shared.both.includes(a.picked[0]) ? "Stop backing up" : "Back up on both laptops"; onClicked: Shared.backUp(a.picked[0], !Shared.both.includes(a.picked[0])) }
            }
        }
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
    Ask {
        shown: a.sure.length > 0; title: a.sure.length === 1 ? "Delete “" + a.sure[0].split("/").pop() + "”?" : "Delete " + a.sure.length + " items?"
        body: "This drive has no trash, so it can’t be undone."; yes: "Delete"
        onAnswered: ok => { if (ok) b.remove(a.sure); a.sure = []; grid.forceActiveFocus() }
    }
}
