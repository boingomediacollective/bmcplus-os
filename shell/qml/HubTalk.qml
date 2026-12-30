import QtQuick
import QtQuick.Controls.Basic
import BMC.System
import "hub.js" as Words
import "talk.js" as Say
// Messages between the founders: writing, files, BMC+ items, and where calls start.
Item {
    id: p
    property var app
    readonly property bool linked: !!Talk.other.name
    readonly property bool active: linked && Window.active && visible
    readonly property string who: Say.first(Talk.other.name)
    property var replying: null        // the message being answered
    property var editing: null
    property var files: []             // waiting to be sent
    property string shown              // the message that was jumped to
    property bool side: false          // everything that was shared
    property string query
    property bool looking: false       // searching
    readonly property var hits: looking && query ? (Talk.messages.count, Talk.messages.search(query)) : []
    property int hit: 0
    property bool busyMenu: menu.visible || marks.visible
    onActiveChanged: { Talk.looking = active; if (active) Talk.tell("seen") }
    Component.onCompleted: Talk.looking = active
    Component.onDestruction: Talk.looking = false
    Connections {
        target: Talk
        function onSaid(item) { if (p.active) Talk.tell("seen"); else list.fresh++ }
        function onWrote() { list.toEnd() }
        function onFetched(path) { HubData.said("Saved in Downloads.", false, null) }
    }

    function jump(id) { const at = Talk.messages.place(id); if (at < 0) return; list.stick = false; list.positionViewAtIndex(at, ListView.Center); shown = id; unshow.restart() }
    Timer { id: unshow; interval: 2500; onTriggered: p.shown = "" }
    function find(step) { if (!hits.length) return; hit = (hit + step + hits.length) % hits.length; list.stick = false; list.positionViewAtIndex(hits[hit], ListView.Center); shown = Talk.messages.at(hits[hit]).id }
    onHitsChanged: { hit = 0; if (hits.length) find(0); else shown = "" }
    function answer(item) { editing = null; replying = item; box.forceActiveFocus() }
    function edit(item) { replying = null; editing = item; box.text = item.text; box.cursorPosition = box.length; box.forceActiveFocus() }
    function leave() { if (editing) box.text = ""; editing = null; replying = null }
    function add(paths) { const good = paths.filter(f => { const k = Files.kindAt(f); return k && k !== "folder" }); if (good.length < paths.length) HubData.said("Folders can’t be sent. Zip it first.", true, null); files = files.concat(good.filter(f => !files.includes(f))).slice(0, 20); box.forceActiveFocus() }
    function send() {
        const text = box.text.trim()
        if (editing) { if (text && text !== editing.text) Talk.tell("edit", { id: editing.id, text: text }); leave(); return }
        if (!text && !files.length) return
        Talk.sendFiles(files, text, replying?.id ?? "")
        box.text = ""; files = []; replying = null; typed.last = 0
    }
    function openCard(c) { if (c.page === "places") { app.go("places"); app.place = c.id } else if (c.page === "scripts" || c.page === "live" || c.page === "news") app.go(c.page); else app.open({ page: "shows", id: c.id }) }
    function markFor(item, by) { marks.item = item; const at = by.mapToItem(p, 0, 0); marks.x = Math.max(8, Math.min(p.width - marks.width - 8, at.x - marks.width / 2)); marks.y = at.y > 60 ? at.y - marks.height - 4 : at.y + 34; marks.open() }
    function menuFor(item) {
        const f = item.files ?? [], here = f.length === 1 ? Talk.files[item.id + "/0"] : null
        menu.show([
            !item.old && !item.gone && { name: "Reply", icon: "reply", go: () => answer(item) },
            item.text && { name: "Copy", icon: "clipboard", go: () => Talk.copy(item.text) },
            here?.state === "here" && { name: "Show in Files", icon: "files", go: () => Shell.reveal(here.path) },
            !item.mine && f.length > 0 && !item.gone && { name: f.length > 1 ? "Save all to Downloads" : "Save to Downloads", icon: "down", off: !Talk.other.on && !f.every((x, i) => Talk.files[item.id + "/" + i]?.state === "here"), go: () => f.forEach((x, i) => Talk.tell("fetch", { id: item.id, n: i, keep: true })) },
            item.mine && !item.old && item.text && { name: "Edit", icon: "edit", go: () => edit(item) },
            item.mine && !item.old && { line: true },
            item.mine && !item.old && { name: "Delete for both", icon: "trash", go: () => app.confirm("Delete this message?", "It goes away on both laptops. Files " + who + " already saved stay with them.", "Delete", () => Talk.tell("drop", { id: item.id })) }])
    }

    Column {
        visible: !Talk.running; anchors.centerIn: parent; spacing: 8; width: Math.min(400, parent.width - 48)
        T { text: "Messages aren’t running"; font.pixelSize: 20; font.weight: Font.DemiBold; width: parent.width; horizontalAlignment: Text.AlignHCenter }
        T { text: "They start again by themselves in a moment."; quiet: true; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap }
    }
    Loader { anchors.fill: parent; active: Talk.running && !p.linked; sourceComponent: TalkLink {} }

    // ---- The conversation ----
    Item {
        id: talk
        visible: Talk.running && p.linked
        anchors { fill: parent; rightMargin: p.side && !p.app?.narrow ? 280 : 0 }
        Item {
            id: head
            x: 24; width: parent.width - 48; height: 66; z: 3   // the names of its buttons reach over the messages
            TalkFace { id: face; name: Talk.other.name ?? ""; size: 40; on: Talk.other.on ? 1 : 0; anchors.verticalCenter: parent.verticalCenter }
            Column {
                x: 54; width: parent.width - buttons.width - 66; anchors.verticalCenter: parent.verticalCenter
                T { text: Talk.other.name ?? ""; font.pixelSize: 18; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
                T { quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight; text: Talk.typing ? "Writing…" : Talk.other.on ? "On their laptop now" : "Not connected. Messages wait on your laptop until they are." }
            }
            Row {
                id: buttons
                spacing: 8; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                component Tool: Btn { height: 38; Accessible.name: tipText; property string tipText; z: hovered ? 1 : 0; Tip { text: parent.tipText } }
                Tool { label: ""; icon: "search"; tipText: "Search messages"; onClicked: { p.looking = !p.looking; if (p.looking) q.box.forceActiveFocus(); else p.query = "" } }
                Tool { label: ""; icon: "files"; tipText: "Everything you shared"; onClicked: p.side = !p.side }
                Tool { label: ""; icon: "more"; tipText: "More"; onClicked: menu.show([
                    { name: "Ask " + p.who + " for help", icon: "help", off: !Talk.other.on || !!Talk.call.id, go: () => Talk.tell("ring", { video: false, help: true }) },
                    { name: "Microphone and camera", icon: "gear", go: () => gear.shown = true }, { line: true },
                    { name: "Unlink the laptops", icon: "close", go: () => p.app.confirm("Unlink from " + p.who + "’s laptop?", "Messages, files and calls stop between the two laptops until you join them again with a new code. What’s here stays here.", "Unlink", () => Talk.tell("unlink")) }]) }
                Tool { label: ""; icon: "phone-call"; tipText: "Call " + p.who; visible: !Talk.call.id; enabled: !!Talk.other.on; onClicked: Talk.tell("ring", { video: false }) }
                Btn { height: 38; visible: !Talk.call.id; label: "Video call"; icon: "video"; main: true; enabled: !!Talk.other.on; onClicked: Talk.tell("ring", { video: true }) }
                Btn { height: 38; visible: !!Talk.call.id; label: "Open the call"; icon: "window"; main: true; onClicked: Talk.showCall() }
            }
            Rectangle { width: parent.width; height: 1; color: Theme.fill2; anchors.bottom: parent.bottom }
        }
        Row {
            id: finder
            visible: p.looking; x: 24; y: 74; width: parent.width - 48; height: visible ? 46 : 0; spacing: 8
            HubWell { id: q; width: parent.width - 250; hint: "Search messages and file names"; onTyped: p.query = text; onAccepted: p.find(1); Keys.onEscapePressed: { p.looking = false; p.query = "" } }
            T { width: 90; quiet: true; height: 38; verticalAlignment: Text.AlignVCenter; text: !p.query ? "" : p.hits.length ? (p.hit + 1) + " of " + p.hits.length : "Nothing found" }
            Btn { label: ""; icon: "up"; height: 38; Accessible.name: "Earlier"; enabled: p.hits.length > 1; onClicked: p.find(1) }
            Btn { label: ""; icon: "arrow-down"; height: 38; Accessible.name: "Later"; enabled: p.hits.length > 1; onClicked: p.find(-1) }
            Btn { label: ""; icon: "close"; height: 38; Accessible.name: "Close search"; onClicked: { p.looking = false; p.query = "" } }
        }
        ListView {
            id: list
            property bool stick: true
            property int fresh: 0
            anchors { left: parent.left; right: parent.right; top: finder.bottom; bottom: write.top; leftMargin: 24; rightMargin: 24 }
            topMargin: 6; bottomMargin: 14; clip: true; boundsBehavior: Flickable.StopAtBounds; reuseItems: false; cacheBuffer: 600
            model: Talk.messages; ScrollBar.vertical: ScrollBar { onPressedChanged: if (!pressed) list.stick = list.atYEnd }
            delegate: TalkBubble { page: p; last: index === list.count - 1 || (item.mine && index === list.mineLast) }
            property int mineLast: -1
            function count_() { let i = count - 1; while (i >= 0 && !Talk.messages.at(i).mine) i--; mineLast = i }
            function toEnd() { stick = true; fresh = 0; Qt.callLater(() => { positionViewAtEnd(); Qt.callLater(positionViewAtEnd) }) }
            onCountChanged: { count_(); if (stick) toEnd() }
            onContentHeightChanged: if (stick && !moving) Qt.callLater(positionViewAtEnd)
            onHeightChanged: if (stick) Qt.callLater(positionViewAtEnd)
            onMovingChanged: if (!moving) { stick = atYEnd; if (stick) fresh = 0 }
            Component.onCompleted: { count_(); toEnd() }
        }
        T { visible: list.count === 0; anchors.centerIn: list; width: Math.min(360, list.width); horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; quiet: true; font.pixelSize: 15; text: "You and " + p.who + " are joined. Write the first message, or drop a file here." }
        Btn { visible: !list.stick && !list.atYEnd; label: list.fresh ? Words.many(list.fresh, "new message") : "Newest"; icon: "arrow-down"; main: list.fresh > 0; anchors { bottom: write.top; bottomMargin: 10; horizontalCenter: list.horizontalCenter } onClicked: list.toEnd()
            Rectangle { z: -1; anchors.fill: parent; radius: 7; color: Theme.solid } }

        // ---- Writing ----
        Column {
            id: write
            x: 24; width: parent.width - 48; spacing: 8; anchors { bottom: parent.bottom; bottomMargin: 18 }
            Item {
                visible: !!(p.replying || p.editing); width: parent.width; height: 34
                Rectangle { anchors.fill: parent; radius: 8; color: Theme.fill }
                Glyph { name: p.editing ? "edit" : "reply"; size: 15; x: 12; color: Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
                T { x: 38; width: parent.width - 84; elide: Text.ElideRight; quiet: true; anchors.verticalCenter: parent.verticalCenter; text: p.editing ? "Editing your message" : p.replying ? (p.replying.mine ? "Your message: " : p.who + ": ") + Say.brief(p.replying) : "" }
                Press { solid: true; width: 34; height: 34; label: "Cancel"; anchors.right: parent.right; onClicked: p.leave(); Glyph { name: "close"; size: 14; color: Theme.quiet; anchors.centerIn: parent } }
            }
            Flow {
                visible: p.files.length > 0; width: parent.width; spacing: 6
                Repeater {
                    model: p.files
                    Rectangle {
                        id: chip
                        required property string modelData
                        width: Math.min(240, cn.implicitWidth + 78); height: 42; radius: 9; color: Theme.fill
                        FileFace { size: 30; x: 4; path: chip.modelData; name: cn.text; kind: Files.kindAt(chip.modelData); anchors.verticalCenter: parent.verticalCenter }
                        T { id: cn; x: 46; width: parent.width - 78; elide: Text.ElideMiddle; text: chip.modelData.split("/").pop(); anchors.verticalCenter: parent.verticalCenter }
                        Press { solid: true; width: 30; height: 42; label: "Take out " + cn.text; anchors.right: parent.right; onClicked: p.files = p.files.filter(f => f !== chip.modelData); Glyph { name: "close"; size: 13; color: Theme.quiet; anchors.centerIn: parent } }
                    }
                }
            }
            Rectangle {
                width: parent.width; height: Math.min(150, Math.max(46, box.implicitHeight)); radius: 12; color: Theme.inputFill; border.width: box.activeFocus ? 2 : 1; border.color: box.activeFocus ? "#6ea8ff" : Qt.alpha(Theme.inputLine, .55)
                Press {
                    solid: true; width: 44; height: 46; label: "Add"; visible: !p.editing; anchors.bottom: parent.bottom
                    onClicked: menu.show([
                        { name: "Pictures and files", icon: "upload", go: () => p.app.chooser.ask(["picture", "video", "sound", "text", "pdf", "zip", "program", "other"], true, f => p.add(f)) },
                        { line: true },
                        { name: "A show or video", icon: "film", off: !HubData.series.length, go: () => pick.ask("shows") },
                        { name: "A script", icon: "script", off: !HubData.scripts.length, go: () => pick.ask("scripts") },
                        { name: "A location", icon: "place", off: !HubData.places.length, go: () => pick.ask("places") }])
                    Glyph { name: "plus"; size: 20; anchors.centerIn: parent; color: parent.hovered ? Theme.ink : Theme.quiet }
                }
                ScrollView {
                    anchors { fill: parent; leftMargin: p.editing ? 6 : 40; rightMargin: 50 }
                    TextArea {
                        id: box
                        wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText; color: Theme.ink; font.family: Theme.font; font.pixelSize: Math.round(15 * Theme.text); selectByMouse: true; selectionColor: "#2168eb"; selectedTextColor: "white"
                        placeholderText: "Write to " + p.who; placeholderTextColor: Theme.quiet; topPadding: 13; bottomPadding: 13; leftPadding: 6; background: null; focus: true
                        Accessible.name: placeholderText
                        onTextChanged: { if (length > 8000) remove(8000, length); typed.tell() }
                        Keys.onPressed: e => {
                            if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) { e.accepted = true; p.send() }
                            else if (e.key === Qt.Key_Escape && (p.editing || p.replying)) { e.accepted = true; p.leave() }
                            else if (e.key === Qt.Key_Up && !text && list.mineLast >= 0) { const i = Talk.messages.at(list.mineLast); if (i.text && !i.gone && !i.old && !i.call) { e.accepted = true; p.edit(i) } }
                            else if (e.matches(StandardKey.Paste)) { const f = Talk.pasted(); if (f.length) { e.accepted = true; p.add(f) } }
                        }
                    }
                }
                Press {
                    id: go
                    readonly property bool can: box.text.trim() !== "" || p.files.length > 0
                    solid: true; width: 34; height: 34; radius: 17; label: p.editing ? "Save" : "Send"; enabled: can; opacity: can ? 1 : .4; anchors { right: parent.right; bottom: parent.bottom; margins: 6 }
                    onClicked: p.send()
                    Rectangle { anchors.fill: parent; radius: 17; color: go.can ? Theme.main : Theme.fill2 }
                    Glyph { name: p.editing ? "check" : "up"; size: 17; color: go.can ? Theme.mainInk : Theme.ink; anchors.centerIn: parent }
                }
            }
        }
        QtObject {
            id: typed
            property real last: 0
            function tell() { const t = Date.now(), on = box.text !== "" && !p.editing; if (on ? t - last > 3500 : last > 0) { last = on ? t : 0; Talk.tell("typing", { on: on }) } }
        }
        Spot { anchors.fill: undefined; x: 12; y: 70; width: parent.width - 24; height: parent.height - 80; act: urls => p.add(Files.locals(urls)); z: containsDrag ? 5 : -1 }
    }

    // ---- Everything that was shared ----
    Rectangle {
        visible: p.side && p.linked; width: 280; height: parent.height; anchors.right: parent.right; color: p.app?.narrow ? Theme.solid : "transparent"
        Rectangle { width: 1; height: parent.height; color: Theme.fill2 }
        T { text: "Shared"; x: 18; y: 22; font.pixelSize: 17; font.weight: Font.DemiBold }
        Press { solid: true; width: 34; height: 34; label: "Close"; y: 16; anchors { right: parent.right; rightMargin: 12 } onClicked: p.side = false; Glyph { name: "close"; size: 15; color: Theme.quiet; anchors.centerIn: parent } }
        ListView {
            anchors { fill: parent; topMargin: 62; leftMargin: 14; rightMargin: 14 } clip: true; spacing: 6; bottomMargin: 14; ScrollBar.vertical: ScrollBar {}
            model: p.side ? (Talk.messages.count, Talk.messages.shared()) : []
            delegate: TalkFile { required property var modelData; width: ListView.view.width; about: modelData.about; item: modelData.item; n: modelData.n; page: p }
            T { visible: parent.count === 0; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "Files and pictures either of you sends are kept together here." }
        }
    }

    Pop { id: menu }
    Popup {
        id: marks
        property var item: ({})
        padding: 5; width: 6 * 38 + 10; height: 48; parent: p
        background: Rectangle { radius: 24; color: Theme.solid; border.color: Theme.ring }
        contentItem: Row {
            Repeater {
                model: Say.MARKS
                Press {
                    id: m
                    required property var modelData
                    readonly property bool on: marks.item.mark === modelData.id
                    solid: true; width: 38; height: 38; radius: 19; label: modelData.name; ringInside: true; Accessible.checked: on
                    z: hovered ? 1 : 0; Tip { text: m.label; y: -30 }
                    onClicked: { Talk.tell("mark", { id: marks.item.id, mark: on ? "" : modelData.id }); marks.close() }
                    Rectangle { anchors.fill: parent; anchors.margins: 2; radius: 17; color: m.on ? Theme.on : m.hovered ? Theme.fill2 : "transparent" }
                    Glyph { name: m.modelData.icon; size: 18; color: m.on ? Theme.pickInk : Theme.ink; anchors.centerIn: parent }
                }
            }
        }
    }
    TalkPick { id: pick; app: p.app; onPicked: card => { Talk.tell("say", { card: card, text: box.text.trim(), reply: p.replying?.id ?? "" }); box.text = ""; p.replying = null } }
    Rectangle {
        id: gear
        property bool shown: false
        visible: shown; anchors.fill: parent; color: Qt.rgba(0, 0, 0, .5); z: 90
        Keys.onEscapePressed: shown = false
        MouseArea { anchors.fill: parent; hoverEnabled: true; onClicked: gear.shown = false; onWheel: {} }
        Glass { tint: Theme.solid; radius: 16; width: 380; height: g.implicitHeight + 44; anchors.centerIn: parent
            MouseArea { anchors.fill: parent }
            CallGear { id: g; x: 22; y: 22; width: parent.width - 44; on: gear.shown; Btn { label: "Done"; main: true; anchors.right: parent.right; onClicked: gear.shown = false } } }
    }
}
