import QtQuick
import BMC.System
// Task Manager: what is open, what it uses, and a way to close what is stuck.
FocusScope {
    id: a
    property string page: "apps"
    property string sort: "mem"
    property var picked: null       // {id} for an app, {pid, since, name} for a program
    property string problem
    property var asking: null
    focus: true
    Component.onCompleted: Tasks.watching = true
    Component.onDestruction: Tasks.watching = false

    function size(b) { return b >= 1e9 ? (b / 1e9).toFixed(1) + " GB" : b >= 1e6 ? Math.round(b / 1e6) + " MB" : Math.round(b / 1e3) + " KB" }
    function part(v) { return v > 0 && v < .01 ? "<1%" : Math.round(v * 100) + "%" }
    function span(s) { const d = Math.floor(s / 86400), h = Math.floor(s / 3600) % 24, m = Math.floor(s / 60) % 60; return (d ? d + (d === 1 ? " day " : " days ") : "") + (d || h ? h + " h " : "") + m + " min" }

    readonly property var windows: {
        const out = [], seen = {}
        for (const t of Tasks.apps) { seen[t.id] = true; out.push({ id: t.id, name: Shell.app(t.id)?.name ?? t.id, cpu: t.cpu, mem: t.mem, count: t.count, ours: false }) }
        for (let i = 0; i < Shell.openApps.count; i++) { const id = Shell.openApps.get(i).appId; if (!seen[id] && id !== "tasks") { seen[id] = true; out.push({ id: id, name: Shell.app(id)?.name ?? id, ours: true }) } }
        return out.sort((x, y) => x.ours !== y.ours ? (x.ours ? 1 : -1) : sort === "name" ? x.name.localeCompare(y.name) : (y[sort] ?? 0) - (x[sort] ?? 0))
    }
    readonly property var programs: {
        const t = find.text.trim().toLowerCase()
        return Tasks.all.filter(p => !t || p.name.toLowerCase().includes(t) || p.about.toLowerCase().includes(t))
            .sort((x, y) => sort === "name" ? x.name.localeCompare(y.name) : y[sort] - x[sort] || x.pid - y.pid)
    }
    function close(atOnce) {
        if (!picked) return
        if (picked.id) {
            const id = picked.id
            if (Tasks.apps.some(t => t.id === id)) atOnce ? problem = Tasks.endApp(id, true) : Shell.quit(id)
            else Shell.quit(id)
        } else problem = Tasks.end(picked.pid, picked.since, atOnce)
        picked = null
    }
    Keys.onDeletePressed: if (picked) close(false)

    SidePane {
        id: side
        Column {
            width: parent.width; spacing: 2
            SideTab { label: "Open apps"; icon: "window"; on: a.page === "apps"; side: a.windows.length; onClicked: { a.page = "apps"; a.picked = null } }
            SideTab { label: "Everything"; icon: "lines"; on: a.page === "all"; side: Tasks.all.length; onClicked: { a.page = "all"; a.picked = null } }
            SideTab { label: "Performance"; icon: "pulse"; on: a.page === "perf"; onClicked: { a.page = "perf"; a.picked = null } }
        }
        Column {
            anchors.bottom: parent.bottom; width: parent.width; spacing: 9; bottomPadding: 6
            component Meter: Column {
                property string name
                property real v
                property string says
                x: 8; width: parent.width - 16; spacing: 5
                Item { width: parent.width; height: 16; T { text: parent.parent.name; font.pixelSize: 13; quiet: true } T { text: parent.parent.says; font.pixelSize: 13; anchors.right: parent.right } }
                Rectangle { width: parent.width; height: 4; radius: 2; color: Theme.fill2; Rectangle { height: 4; radius: 2; width: parent.width * Math.min(1, parent.parent.v); color: parent.parent.v > .9 ? Theme.error : Theme.main } }
            }
            Meter { name: "Processor"; v: Sys.cpu; says: a.part(Sys.cpu) }
            Meter { name: "Memory"; v: Sys.memTotal ? Sys.memUsed / Sys.memTotal : 0; says: Sys.memUsed.toFixed(1) + " of " + Sys.memTotal.toFixed(1) + " GB" }
        }
    }

    Item {
        visible: a.page !== "perf"
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom }
        Item {
            id: head
            width: parent.width; height: 54
            SearchBox { id: find; visible: a.page === "all"; x: 14; y: 10; width: Math.min(260, parent.width * .45); hint: "Find a program" }
            T { visible: a.page === "apps"; x: 20; text: "Pick one to close it"; quiet: true; anchors.verticalCenter: parent.verticalCenter }
            Row {
                spacing: 8; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                Btn { label: "Force close"; enabled: a.picked !== null && a.picked.safe !== false && !a.picked.ours; onClicked: a.asking = a.picked }
                Btn { label: "Close"; main: true; enabled: a.picked !== null && a.picked.safe !== false; onClicked: a.close(false) }
            }
        }
        Row {
            id: cols
            anchors { top: head.bottom; left: parent.left; right: parent.right; leftMargin: 14; rightMargin: 14 } height: 28
            component Col: Press {
                property string by
                height: 28
                Accessible.role: Accessible.ColumnHeader
                onClicked: a.sort = by
                T { text: parent.label; font.pixelSize: 13; font.weight: a.sort === parent.by ? Font.DemiBold : Font.Normal; quiet: a.sort !== parent.by; anchors { verticalCenter: parent.verticalCenter; left: parent.by === "name" ? parent.left : undefined; leftMargin: 10; right: parent.by === "name" ? undefined : parent.right; rightMargin: 10 } }
            }
            Col { label: "Name"; by: "name"; width: parent.width - 200 }
            Col { label: "Processor"; by: "cpu"; width: 100 }
            Col { label: "Memory"; by: "mem"; width: 100 }
        }
        Rectangle { anchors.top: cols.bottom; width: parent.width; height: 1; color: Theme.fill2 }
        ListView {
            id: list
            anchors { fill: parent; topMargin: 83; leftMargin: 14; rightMargin: 14; bottomMargin: a.problem ? 40 : 8 } clip: true; boundsBehavior: Flickable.StopAtBounds
            // The numbers move every two seconds, so the list keeps its place.
            model: (a.page === "apps" ? a.windows : a.programs).length
            delegate: Press {
                id: r
                required property int index
                readonly property var it: (a.page === "apps" ? a.windows : a.programs)[index] ?? ({})
                readonly property bool on: a.picked !== null && (it.id ? a.picked.id === it.id : a.picked.pid === it.pid)
                width: ListView.view.width; height: a.page === "apps" ? 46 : 38; ringInside: true; label: it.name ?? ""
                Accessible.role: Accessible.ListItem; Accessible.selected: on
                onClicked: { a.problem = ""; a.picked = it }
                Rectangle { anchors.fill: parent; radius: 7; color: r.on ? Theme.on : r.hovered ? Theme.fill : "transparent" }
                AppIcon { id: pic; visible: a.page === "apps"; app: r.it.id ?? ""; size: 30; x: 8; anchors.verticalCenter: parent.verticalCenter }
                Column {
                    x: pic.visible ? 50 : 10; width: parent.width - x - 200; anchors.verticalCenter: parent.verticalCenter
                    T { text: r.it.name ?? ""; width: parent.width; elide: Text.ElideRight; color: r.on ? Theme.pickInk : Theme.ink; font.weight: Font.Medium }
                    T { visible: text !== ""; text: a.page === "all" ? (r.it.mine ? "" : "System") : r.it.count > 1 ? r.it.count + " parts" : ""; font.pixelSize: 12; color: r.on ? Theme.pickInk : Theme.quiet }
                }
                T { visible: r.it.ours !== true; text: a.part(r.it.cpu ?? 0); color: r.on ? Theme.pickInk : Theme.ink; anchors { right: parent.right; rightMargin: 110; verticalCenter: parent.verticalCenter } }
                T { visible: r.it.ours !== true; text: a.size(r.it.mem ?? 0); color: r.on ? Theme.pickInk : Theme.ink; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } }
                T { visible: r.it.ours === true; text: "Part of bmcOS"; font.pixelSize: 13; color: r.on ? Theme.pickInk : Theme.quiet; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } }
            }
        }
        T { visible: list.count === 0; text: a.page === "apps" ? "No other apps are open." : "Nothing is called that."; quiet: true; anchors.centerIn: list }
        T { visible: a.problem !== ""; text: a.problem; color: Theme.error; x: 20; anchors { bottom: parent.bottom; bottomMargin: 12 } }
    }

    Flickable {
        visible: a.page === "perf"
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom } clip: true; contentHeight: grid.implicitHeight + 40; boundsBehavior: Flickable.StopAtBounds
        Grid {
            id: grid
            readonly property int across: width > 520 ? 2 : 1
            x: 20; y: 20; width: parent.width - 40; columns: across; spacing: 14
            component Card: Rectangle {
                property string name
                property string says
                property string info
                property var trail: []
                width: (grid.width - (grid.across - 1) * 14) / grid.across; height: 168; radius: 12; color: Theme.fill
                T { x: 16; y: 14; text: parent.name; quiet: true }
                T { x: 16; y: 32; text: parent.says; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5 }
                T { anchors { right: parent.right; rightMargin: 16 } y: 14; text: parent.info; quiet: true; font.pixelSize: 13; width: parent.width * .55; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight }
                Trail { points: parent.trail; x: 16; y: 78; width: parent.width - 32; height: 74 }
            }
            Card { name: "Processor"; says: a.part(Sys.cpu); info: Sys.hardware.processor ?? ""; trail: Sys.cpuTrail }
            Card { name: "Memory"; says: Sys.memUsed.toFixed(1) + " GB"; info: "of " + Sys.memTotal.toFixed(1) + " GB"; trail: Sys.memTrail }
            Card { visible: Sys.hasGpu; name: "Graphics"; says: a.part(Sys.gpu); info: Sys.hardware.graphics ?? ""; trail: Sys.gpuTrail }
            Card { name: "Drives"; says: a.size(Tasks.disk) + "/s"; info: "Reading and writing"; trail: Tasks.diskTrail }
            Card { name: "Internet and network"; says: a.size(Tasks.net) + "/s"; info: "In and out"; trail: Tasks.netTrail }
            Card { name: "On for"; says: a.span(Tasks.up); info: Tasks.all.length + " programs running" }
        }
    }
    Ask {
        shown: a.asking !== null; title: "Force close " + (a.asking?.name ?? "") + "?"; body: "Anything you haven’t saved in it is lost."; yes: "Force close"
        onAnswered: ok => { a.asking = null; if (ok) a.close(true) }
    }
}
