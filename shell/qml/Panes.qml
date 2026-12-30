import QtQuick
import BMC.System
// Everything that drops from the top bar. Click outside or press Escape to close.
Item {
    id: p
    focus: true
    Keys.onEscapePressed: Shell.pane = ""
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

    Sheet {
        id: quick
        name: "quick"; x: parent.width - width - 14; width: 340; gap: 10
        onShownChanged: if (shown) { Net.clearProblem(); Net.refresh(true); Audio.refresh() }
        Item {
            width: parent.width; height: 26
            Head { text: "Wi-Fi" }
            Switch { visible: Net.available; label: "Wi-Fi"; on: Net.on; onFlipped: v => Net.setOn(v); anchors.right: parent.right }
        }
        T { visible: Net.wired; quiet: true; text: "Connected by cable." }
        T { visible: !Net.available; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "No Wi-Fi adapter found on this laptop." }
        WifiList { visible: Net.available; width: parent.width }
        Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
        component Dial: Item {
            property string icon; property alias label: sl.label; property alias value: sl.value
            signal moved(real v); signal tapped()
            width: parent.width; height: 30
            Press { width: 28; height: 28; label: parent.label; anchors.verticalCenter: parent.verticalCenter; onClicked: parent.tapped(); Glyph { name: parent.parent.icon; anchors.centerIn: parent } }
            Slide { id: sl; x: 40; width: parent.width - 40; anchors.verticalCenter: parent.verticalCenter; onMoved: v => parent.moved(v) }
        }
        Dial { visible: Audio.available; icon: Audio.muted ? "mute" : "sound"; label: "Volume"; value: Audio.muted ? 0 : Audio.volume; onMoved: v => Audio.volume = v; onTapped: Audio.muted = !Audio.muted }
        T { visible: !Audio.available; quiet: true; text: "No speakers or headphones found." }
        Dial { visible: Sys.hasBrightness; icon: "sun"; label: "Brightness"; value: Sys.brightness; onMoved: v => Sys.brightness = v }
        T { visible: Sys.hasBattery; quiet: true; text: "Battery " + Sys.battery + "%" + (Sys.charging ? ", plugged in" : "") }
    }

    Sheet {
        id: find
        name: "find"; x: (parent.width - width) / 2; y: 8; width: Math.max(440, Math.min(560, p.width * .36)); gap: 8
        property int at: 0
        readonly property var pages: [["Background and look", "look"], ["Dock", "dock"], ["Widgets", "widgets"], ["Sound", "sound"], ["Brightness", "screen"], ["Touchpad", "touch"], ["Power and performance", "power"], ["Wi-Fi", "wifi"], ["Lock and PIN", "lock"], ["Account and BMC+ sign-in", "account"], ["Keyboard shortcuts", "keys"], ["About this laptop", "about"]]
        readonly property var hits: {
            const q = query.text.trim().toLowerCase()
            const all = Shell.apps.map(a => ({ name: a.name, kind: "App", app: a.id, go: () => Shell.open(a.id) }))
                .concat(find.pages.map(s => ({ name: s[0], kind: "Setting", app: "settings", go: () => Shell.open("settings", s[1]) })))
                .concat(Files.items.map(f => ({ name: f.name, kind: f.folder ? "Folder" : "File", path: f.path, face: f.kind, go: () => Shell.openFile(f.path, f.kind) })))
                .concat(q && seek.query ? seek.items.filter(f => !Files.items.some(d => d.path === f.path)).map(f => ({ name: f.name, kind: f.folder ? "Folder" : "File", path: f.path, face: f.kind, go: () => Shell.openFile(f.path, f.kind) })) : [])
                .concat([{ name: "Lock", kind: "Action", icon: "lock", go: () => Shell.lock() }, { name: "Restart", kind: "Action", icon: "restart", go: () => Sys.restart() }, { name: "Shut down", kind: "Action", icon: "power", go: () => Sys.powerOff() }])
            const hit = q ? all.filter(x => x.name.toLowerCase().includes(q)) : all.slice(0, 5)
            return hit.sort((a, b) => q ? (b.name.toLowerCase().startsWith(q) - a.name.toLowerCase().startsWith(q)) : 0).slice(0, 7)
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
