import QtQuick
import BMC.System
// Widgets, the files on the desktop, and the trash bin.
Item {
    id: d
    property date now: new Date()
    readonly property real side: width - 264 - 16
    Timer { interval: 1000; running: d.visible; repeat: true; onTriggered: { const n = new Date(); if (n.getMinutes() !== d.now.getMinutes()) d.now = n } }

    property string hot
    Lift { id: lifter }
    Spot { to: Desk.home + "/Desktop"; quietly: true }
    TapHandler { onTapped: { if (d.hot) return; Shell.pane = ""; menu.visible = false; grid.chosen = "" } }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: e => { if (!d.hot) menu.show(e.position.x, e.position.y, "") } }

    readonly property var stack: {
        let y = 78, out = {}
        const tall = { perf: Sys.hasGpu ? 160 : 122, export: 72, cal: 318, clock: 92, notes: 150 }
        for (const k of ["perf", "export", "cal", "clock", "notes"]) if (Shell.widgets.includes(k)) { out[k] = y; y += tall[k] + 14 }
        return out
    }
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
        T { quiet: true; text: "Nothing is exporting."; font.pixelSize: 13 }
    }
    Widget {
        id: cal
        key: "cal"; visible: Shell.widgets.includes(key); homeX: d.side; homeY: d.stack.cal ?? 364; gap: 10
        readonly property int lead: new Date(d.now.getFullYear(), d.now.getMonth(), 1).getDay()
        readonly property int days: new Date(d.now.getFullYear(), d.now.getMonth() + 1, 0).getDate()
        Head { text: Qt.formatDate(d.now, "MMMM yyyy") }
        Grid {
            columns: 7; rowSpacing: 3
            Repeater { model: ["S", "M", "T", "W", "T", "F", "S"]; T { required property string modelData; width: 33; height: 22; text: modelData; quiet: true; font.pixelSize: 13; horizontalAlignment: Text.AlignHCenter } }
            Repeater {
                model: cal.lead + cal.days
                Item {
                    required property int index
                    readonly property int day: index - cal.lead + 1
                    readonly property bool today: day === d.now.getDate()
                    width: 33; height: 26
                    Rectangle { visible: parent.today; anchors.fill: parent; anchors.leftMargin: 1; anchors.rightMargin: 1; radius: 7; color: Theme.on }
                    T { anchors.centerIn: parent; text: parent.day > 0 ? parent.day : ""; font.pixelSize: 13; font.weight: parent.today ? Font.DemiBold : Font.Normal; color: parent.today ? Theme.pickInk : Theme.ink }
                }
            }
        }
        Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
        T { quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap; text: "Premieres, lives and shoots show here once BMC Hub is on." }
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

    // Files and folders, top to bottom from the left.
    Flow {
        id: grid
        property string chosen
        property string editing
        x: Shell.dockLeft ? 104 : 20; y: 70; width: Math.max(100, d.side - x - 20); height: d.height - 230
        flow: Flow.TopToBottom; spacing: 8
        Repeater {
            model: Files.items
            Item {
                id: it
                required property var modelData
                width: 96; height: 100
                Rectangle { anchors.fill: parent; radius: 10; color: grid.chosen === it.modelData.name ? Qt.rgba(.13, .41, .92, .45) : hov.hovered ? Qt.rgba(1, 1, 1, .1) : "transparent" }
                HoverHandler { id: hov; onHoveredChanged: if (hovered) d.hot = it.modelData.name; else if (d.hot === it.modelData.name) d.hot = "" }
                Spot { enabled: it.modelData.folder; to: it.modelData.path }
                DragHandler { target: null; onActiveChanged: if (active && !grid.editing) { grid.chosen = it.modelData.name; menu.visible = false; lifter.start(it, centroid.pressPosition, [it.modelData.path]) } }
                Component.onDestruction: if (d.hot === it.modelData.name) d.hot = ""
                TapHandler { onTapped: { grid.chosen = it.modelData.name; menu.visible = false } onDoubleTapped: Shell.openFile(it.modelData.path, it.modelData.kind) }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: e => { grid.chosen = it.modelData.name; const p = it.mapToItem(d, e.position.x, e.position.y); menu.show(p.x, p.y, it.modelData.name) } }
                FileFace { kind: it.modelData.kind; path: it.modelData.path; name: it.modelData.name; y: 4; anchors.horizontalCenter: parent.horizontalCenter }
                T {
                    visible: grid.editing !== it.modelData.name
                    anchors { top: parent.top; topMargin: 64; left: parent.left; right: parent.right; margins: 4 }
                    text: it.modelData.name; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                    color: Shell.wall === "ice" ? "#0a1c3a" : "white"; font.pixelSize: 13
                }
                Rectangle {
                    visible: grid.editing === it.modelData.name
                    y: 64; width: parent.width; height: 26; radius: 5; color: Theme.solid; border.color: "#6ea8ff"; border.width: 2
                    TextInput {
                        id: edit
                        anchors { fill: parent; margins: 5 } color: Theme.ink; font.family: "Geist"; font.pixelSize: 13; clip: true; selectByMouse: true
                        Accessible.name: "New name"
                        onVisibleChanged: if (visible) { text = it.modelData.name; forceActiveFocus(); selectAll() }
                        Component.onCompleted: if (visible) { text = it.modelData.name; forceActiveFocus(); selectAll() }
                        onEditingFinished: {
                            if (grid.editing !== it.modelData.name) return
                            grid.editing = ""
                            const problem = Files.rename(it.modelData.name, text)
                            if (problem) Shell.notify("info", "That name didn’t work", problem)
                        }
                        Keys.onEscapePressed: grid.editing = ""
                    }
                }
            }
        }
    }

    Press {
        id: bin
        label: Files.trashed.length ? "Trash, " + Files.trashed.length + " inside" : "Trash, empty"
        x: Shell.dockLeft ? 104 : 20; y: d.height - 196; width: 92; height: 98; radius: 10
        onClicked: Shell.open("trash")
        Rectangle { anchors.fill: parent; radius: 10; color: Qt.rgba(1, 1, 1, bin.hovered ? .1 : 0) }
        Spot { act: files => Shell.bin(Files.locals(files)) }
        AppIcon { app: "trash"; bare: true; size: 64; anchors.horizontalCenter: parent.horizontalCenter; y: 6 }
        T { text: "Trash"; color: Shell.wall === "ice" ? "#0a1c3a" : "white"; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 6 } }
    }

    Glass {
        id: menu
        property string about
        visible: false; tint: Theme.panel; width: 210; height: mcol.implicitHeight + 12; radius: 11; z: 50
        function show(px, py, name) { about = name; visible = true; x = Math.min(px, d.width - width - 8); y = Math.min(py, d.height - height - 8) }
        Column {
            id: mcol
            x: 6; y: 6; width: parent.width - 12
            component Item_: MenuLine { onClicked: menu.visible = false }
            Item_ { visible: !menu.about; icon: "plus"; label: "New folder"; onClicked: { const n = Files.newFolder(); if (n) { grid.chosen = n; grid.editing = n } } }
            Item_ { visible: !menu.about; icon: "paint"; label: "Change background"; onClicked: Shell.open("settings", "look") }
            Item_ { visible: !menu.about; icon: "grid"; label: "Edit widgets"; onClicked: Shell.pane = "widgets" }
            Item_ { visible: menu.about; icon: "files"; label: "Open"; onClicked: { const f = Files.items.find(i => i.name === menu.about); if (f) Shell.openFile(f.path, f.kind) } }
            Item_ { visible: menu.about; icon: "sliders"; label: "Rename"; onClicked: grid.editing = menu.about }
            Item_ { visible: menu.about; icon: "trash"; label: "Move to Trash"; onClicked: if (Files.moveToTrash(menu.about)) Audio.play("trash") }
        }
    }
}
