import QtQuick
import BMC.System
// Everything that drops from the top bar. Click outside or press Escape to close.
Item {
    id: p
    focus: true
    Keys.onEscapePressed: Shell.pane === "quick" ? quick.leave() : Shell.pane = ""
    MouseArea { anchors.fill: parent; onPressed: Shell.pane = "" }
    component Head: T { font.pixelSize: 18; font.weight: Font.DemiBold; font.letterSpacing: -.2 }
    component Sheet: Glass {
        id: sh
        property string name
        property alias gap: scol.spacing
        default property alias content: scol.data
        readonly property bool shown: Shell.pane === name
        tint: Theme.panel; visible: shown; y: 54
        height: Math.min(scol.implicitHeight + 32, p.height - 70)
        MouseArea { anchors.fill: parent }
        Column { id: scol; x: 16; y: 16; width: parent.width - 32 }
        onShownChanged: if (shown) { rise.restart(); forceActiveFocus() }
        NumberAnimation on opacity { id: rise; from: 0; to: 1; duration: Theme.quick }
    }

    Sheet {
        name: "menu"; x: 14; width: 288
        Glass {
            width: parent.width; height: 148; radius: 9; clip: true
            gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#06080d" } GradientStop { position: .8; color: "#1b2130" } }
            Image { source: Theme.pic("art/plus-crystal.png"); width: 150; height: 150; x: parent.width - 124; y: -30; sourceSize: Qt.size(300, 300) }
            T { x: 16; y: 14; text: "Boingo Media\nCollective"; font.pixelSize: 13; color: "#c5cedd" }
            Column {
                x: 16; anchors { bottom: parent.bottom; bottomMargin: 13 }
                T { text: Account.displayName; font.pixelSize: 20; font.weight: Font.DemiBold; color: "#f1f4f9" }
                T { text: "Founders Edition"; font.pixelSize: 13; color: "#c5cedd" }
            }
        }
        Item { width: 1; height: 8 }
        MenuLine { icon: "sliders"; label: "Settings"; side: "Win I"; onClicked: Shell.open("settings") }
        MenuLine { icon: "grid"; label: "Edit widgets"; onClicked: Shell.pane = "widgets" }
        MenuLine { icon: "windows"; label: "Workspaces and layouts"; side: "Win W"; onClicked: Shell.pane = "spaces" }
        MenuLine { icon: "clipboard"; label: "Clipboard history"; side: "Win V"; onClicked: Shell.pane = "clips" }
        MenuLine { icon: "sun"; label: "Edit control center"; onClicked: Shell.editControls() }
        MenuLine { icon: "info"; label: "Show me around"; onClicked: Shell.lookAround() }
        MenuLine { icon: "keyboard"; label: "Keyboard shortcuts"; onClicked: Shell.open("settings", "keys") }
        Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
        MenuLine { icon: "lock"; label: "Lock"; side: "Win L"; onClicked: Shell.lock() }
        MenuLine { icon: "sleep"; label: "Sleep"; onClicked: { Shell.pane = ""; Sys.sleep() } }
        MenuLine { icon: "restart"; label: "Restart"; onClicked: Sys.restart() }
        MenuLine { icon: "power"; label: "Shut down"; onClicked: Sys.powerOff() }
    }

    Sheet {
        name: "power"; x: parent.width - width - 170; width: 400; gap: 14
        Head { text: "Power" }
        Chips {
            value: Sys.mode; onPicked: id => Sys.mode = id
            options: [{ id: "auto", name: "Automatic" }, { id: "edit", name: "Edit" }, { id: "render", name: "Render" }, { id: "live", name: "Live" }, { id: "quiet", name: "Quiet" }]
        }
        T {
            width: parent.width; wrapMode: Text.WordWrap; quiet: true
            text: Shell.powerWords[Sys.mode]
        }
        component Use: Item {
            property string name; property real v; property string text
            width: parent.width; height: 40
            Rectangle { anchors.fill: parent; radius: 7; color: Theme.fill2; clip: true
                Rectangle { height: parent.height; radius: 7; width: Math.max(14, parent.width * parent.parent.v); color: Theme.fill2; Behavior on width { NumberAnimation { duration: Theme.slow } } } }
            T { x: 14; text: parent.name; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
            T { text: parent.text; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } }
        }
        Btn { label: "Choose where it goes"; icon: "sliders"; onClicked: Shell.open("toolbox", "power") }
        T { text: "In use now"; quiet: true }
        Use { name: "Processor"; v: Sys.cpu; text: Math.round(Sys.cpu * 100) + "%" }
        Use { visible: Sys.hasGpu; name: "Graphics"; v: Sys.gpu; text: Math.round(Sys.gpu * 100) + "%" }
        Use { name: "Memory"; v: Sys.memTotal ? Sys.memUsed / Sys.memTotal : 0; text: Sys.memUsed.toFixed(1) + " of " + Sys.memTotal.toFixed(1) + " GB" }
    }

    Loader { anchors.fill: parent; active: Shell.pane === "tour"; sourceComponent: Tour {} }
    component Full: Loader { id: fl; property string name; anchors.fill: parent; active: Shell.pane === name; onLoaded: { item.show?.(); p.rise(item) } }
    Full { name: "spaces"; sourceComponent: Item { function show() { sp.show() } SpacesPane { id: sp; anchors.horizontalCenter: parent.horizontalCenter; y: 58 } } }
    Full { name: "clips"; sourceComponent: Item { function show() { cp.show() } ClipsPane { id: cp; anchors.centerIn: parent } } }
    Full { name: "screen"; sourceComponent: Item { ScreenAsk { anchors.centerIn: parent } } }
    ControlCenter { id: quick; visible: Shell.pane === "quick"; x: parent.width - width - 14; y: 54; onVisibleChanged: if (visible) { show(); rise(this) } }
    Loader { anchors.fill: parent; active: Shell.pane === "controls"; onLoaded: { item.show(); p.rise(item) }
        sourceComponent: Item { function show() { ed.show() } function leave() { ed.leave() } MouseArea { anchors.fill: parent; onPressed: Shell.pane = "" } ControlEditor { id: ed; anchors.horizontalCenter: parent.horizontalCenter; y: 58 } } }
    NumberAnimation { id: up; property: "opacity"; from: 0; to: 1; duration: Theme.quick }
    function rise(what) { up.stop(); up.target = what; up.start() }

    Pop { id: more; whole: true }
    Sheet {
        id: find
        name: "find"; x: (parent.width - width) / 2; y: 8; width: Math.max(440, Math.min(560, p.width * .36)); gap: 8
        property int at: 0
        readonly property var hits: {
            const q = query.text.trim().toLowerCase()
            const all = Shell.apps.map(a => ({ name: a.name, kind: "App", app: a.id, go: () => Shell.open(a.id) }))
                .concat(q ? Pref.find(q).slice(0, 5).map(s => ({ name: s.title, kind: s.whole ? "Settings" : "Settings, " + s.pageName, app: "settings", sure: true, go: () => Shell.openSetting(s.page, s.whole ? "" : s.title) })) : Shell.recent.slice(0, 3).map(f => ({ name: f.split("/").pop(), kind: "Opened lately", path: f, face: Files.kindAt(f), go: () => Shell.openFile(f, Files.kindAt(f)) })))
                .concat(Files.items.filter(f => f.kind !== "app").map(f => ({ name: f.name, kind: f.folder ? "Folder" : "File", path: f.path, face: f.kind, go: () => Shell.openFile(f.path, f.kind) })))
                .concat(q && seek.query ? seek.items.filter(f => f.kind !== "app" && !Files.items.some(d => d.path === f.path)).map(f => ({ name: f.name, kind: f.folder ? "Folder" : "File", path: f.path, face: f.kind, go: () => Shell.openFile(f.path, f.kind) })) : [])
                .concat(Layouts.saved.map((l, i) => ({ name: l.name, kind: "Layout", icon: "windows", go: () => Layouts.open(i) })))
                .concat([{ name: "Workspaces and layouts", kind: "Action", icon: "windows", go: () => Shell.pane = "spaces" }, { name: "Clipboard history", kind: "Action", icon: "clipboard", go: () => Shell.pane = "clips" }, { name: "Show me around", kind: "Action", icon: "info", go: () => Shell.lookAround() }, { name: "Edit the control center", kind: "Action", icon: "sliders", go: () => Shell.editControls() }, { name: "Lock", kind: "Action", icon: "lock", go: () => Shell.lock() }, { name: "Restart", kind: "Action", icon: "restart", go: () => Sys.restart() }, { name: "Shut down", kind: "Action", icon: "power", go: () => Sys.powerOff() }])
            const hit = q ? all.filter(x => x.sure || x.name.toLowerCase().includes(q)) : all.filter(x => x.kind === "Opened lately").concat(all.slice(0, 5))
            // The app of that name first, then what starts with it, then the rest, each in the order above.
            const rank = x => { const n = x.name.toLowerCase(); return (n === q ? 4 : 0) + (n.startsWith(q) ? 2 : 0) + (x.kind === "App" ? 1 : 0) }
            return (q ? hit.map((x, i) => ({ x: x, i: i, r: rank(x) })).sort((a, b) => b.r - a.r || a.i - b.i).map(y => y.x) : hit).slice(0, 7)
        }
        Browser { id: seek }
        Timer { id: soon; interval: 250; onTriggered: seek.search(query.text) }
        onShownChanged: if (!shown) seek.search(""); else { query.text = ""; at = 0; query.forceActiveFocus() }
        Item {
            width: parent.width; height: 26
            Glyph { name: "search"; size: 16; anchors.verticalCenter: parent.verticalCenter }
            TextInput {
                id: query
                x: 26; width: parent.width - 26; anchors.verticalCenter: parent.verticalCenter; color: Theme.ink; font.family: "Geist"; font.pixelSize: 15; clip: true
                Accessible.name: "Search apps, files and settings"
                onTextChanged: { find.at = 0; soon.restart() }
                Keys.onDownPressed: find.at = Math.min(find.at + 1, find.hits.length - 1)
                Keys.onUpPressed: find.at = Math.max(find.at - 1, 0)
                onAccepted: { const h = find.hits[find.at]; if (h) { Shell.pane = ""; h.go() } }
                T { visible: !query.text; quiet: true; font.pixelSize: 15; text: "Search apps, files and settings" }
            }
        }
        Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
        Column {
            width: parent.width
            Repeater {
                model: find.hits
                Item {
                    required property var modelData
                    required property int index
                    id: hitRow
                    width: parent.width; height: 46
                    Rectangle { visible: hitRow.index === find.at; anchors.fill: parent; radius: 9; color: Theme.fill2 }
                    Press {
                        anchors.fill: parent; radius: 9; ringInside: true; activeFocusOnTab: false; label: hitRow.modelData.name + ", " + hitRow.modelData.kind
                        onClicked: { Shell.pane = ""; hitRow.modelData.go() }
                        onHoveredChanged: if (hovered) find.at = hitRow.index
                        TapHandler {
                            enabled: hitRow.modelData.kind === "App"; acceptedButtons: Qt.RightButton
                            onTapped: { const p = hitRow.mapToItem(more.parent, point.position.x, point.position.y); more.show([{ name: "Open", icon: "up", go: () => { Shell.pane = ""; hitRow.modelData.go() } }, { line: true }].concat(Shell.here(hitRow.modelData.app) ? Shell.appRows(hitRow.modelData.app) : []), p) }
                        }
                        Item {
                            x: 8; width: 32; height: 32; anchors.verticalCenter: parent.verticalCenter
                            AppIcon { visible: !!hitRow.modelData.app; app: hitRow.modelData.app ?? ""; size: 32 }
                            FileFace { visible: !!hitRow.modelData.path; kind: hitRow.modelData.face ?? ""; path: hitRow.modelData.path ?? ""; name: hitRow.modelData.name; size: 30; anchors.centerIn: parent }
                            Rectangle { visible: !!hitRow.modelData.icon; anchors.fill: parent; radius: 8; color: Theme.fill2; Glyph { name: hitRow.modelData.icon ?? ""; anchors.centerIn: parent } }
                        }
                        T { x: 52; width: parent.width - 52 - side.width - 24; text: hitRow.modelData.name; elide: Text.ElideRight; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                        T { id: side; text: hitRow.modelData.kind; quiet: true; font.pixelSize: 13; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } }
                    }
                }
            }
        }
        T { visible: find.hits.length === 0; quiet: true; text: "Nothing matches. Try an app or a setting." }
    }

    Sheet {
        name: "signin"; x: (parent.width - width) / 2; y: Math.max(54, (parent.height - height) / 2 - 40); width: 400
        onShownChanged: if (shown) Qt.callLater(bmc.begin); else bmc.clear()
        Head { text: "Sign in to BMC+" }
        T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; topPadding: 4; text: "Your BMC+ account, the same one as bmcplus.tv." }
        SignIn { id: bmc; width: parent.width; visible: parent.parent.shown; onDone: { Shell.pane = ""; Shell.notify("check", "Signed in to BMC+", Session.email) } }
    }

    Sheet {
        name: "widgets"; x: parent.width - width - 14; width: 320
        Head { text: "Widgets"; bottomPadding: 8 }
        Repeater {
            model: [["perf", "Performance"], ["export", "Exports"], ["cal", "Calendar"], ["clock", "Clock"], ["notes", "Notes"]]
            Line {
                required property var modelData
                required property int index
                first: index === 0; title: modelData[1]
                Switch { label: parent.parent.title; on: Shell.widgets.includes(parent.parent.modelData[0]); onFlipped: Shell.widgets = Shell.flip(Shell.widgets, parent.parent.modelData[0]) }
            }
        }
        Item {
            width: parent.width; height: 44
            T { quiet: true; text: "Drag a widget to move it."; anchors.verticalCenter: parent.verticalCenter }
            Btn { label: "Done"; main: true; anchors { right: parent.right; verticalCenter: parent.verticalCenter } onClicked: Shell.pane = "" }
        }
    }

    Sheet {
        name: "notes"; x: parent.width - width - 14; width: 380; gap: 8
        onShownChanged: if (shown) Shell.unseen = false
        Item {
            width: parent.width; height: 32
            Head { text: "Notifications"; anchors.verticalCenter: parent.verticalCenter }
            Chips { anchors.right: parent.right; options: [{ id: "on", name: "Do not disturb" }]; value: Shell.quietTime ? "on" : ""; onPicked: Shell.quietTime = !Shell.quietTime }
        }
        T { visible: Shell.notices.count === 0; quiet: true; text: "Nothing new." }
        Repeater {
            model: Shell.notices
            Notice { required property var model; required property int index; visible: index < 6; width: parent.width; icon: model.icon; title: model.title; body: model.body; at: model.at; onClicked: Shell.notices.remove(index) }
        }
        Btn { visible: Shell.notices.count > 0; label: "Clear all"; onClicked: Shell.notices.clear() }
    }
}
