import QtQuick
import QtQuick.Controls.Basic
import BMC.System
// Settings. Every page is a file of its own, SetSomething.qml, made of cards with rows. A page only shows what really
// changes something here, and says so when this laptop can't do it. The list of pages is in Pages.qml.
Item {
    id: s
    readonly property var groups: Pages.groups
    readonly property var pages: Pages.all
    readonly property var page: pages.find(p => p.id === Shell.settingsPage) ?? pages[0]
    property var found: []
    property var past: []
    property var ahead: []
    property string last: Shell.settingsPage
    property bool walking: false
    Connections { target: Shell; function onSettingsPageChanged() { if (!s.walking && s.last !== Shell.settingsPage) { s.past = s.past.concat([s.last]).slice(-30); s.ahead = [] } s.last = Shell.settingsPage; flick.contentY = 0; Qt.callLater(s.point) } function onSettingsRowChanged() { Qt.callLater(s.point) } }
    function walk(from, to) { if (!s[from].length) return; const l = s[from].slice(), id = l.pop(); s[to] = s[to].concat([Shell.settingsPage]); s[from] = l; walking = true; Shell.settingsPage = id; walking = false }
    // Brings the row that was searched for into view and lights it up for a moment.
    function point() {
        const want = Shell.settingsRow
        if (!want || !body.item) return
        const look = o => { if (o.title === want && o.visible && o.height > 0) return o; for (const c of o.children ?? []) { const r = look(c); if (r) return r } return null }
        const row = look(body.item)
        if (!row) return
        const y = row.mapToItem(sheet, 0, 0).y
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, y - 90))
        mark.y = Qt.binding(() => row.mapToItem(sheet, 0, 0).y); mark.x = row.mapToItem(sheet, 0, 0).x - 8; mark.width = row.width + 16; mark.height = row.height
        glow.restart(); Shell.settingsRow = ""
    }
    Shortcut { sequences: ["Ctrl+F", StandardKey.Find]; onActivated: search.forceActiveFocus() }
    Shortcut { sequence: "Alt+Left"; onActivated: s.walk("past", "ahead") }
    Shortcut { sequence: "Alt+Right"; onActivated: s.walk("ahead", "past") }

    Rectangle { id: side; width: Math.round(236 * Math.max(1, Math.min(1.35, Theme.text))); height: parent.height; color: Theme.fill; Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Theme.fill2 } }
    Field {
        id: search
        x: 12; y: 12; width: side.width - 24; height: 34; big: 14; label: "Search settings"; hint: "Search settings"; room: 36
        onTextChanged: { s.found = Pref.find(text); hits.currentIndex = 0 }
        Keys.onDownPressed: hits.currentIndex = Math.min(hits.count - 1, hits.currentIndex + 1)
        Keys.onUpPressed: hits.currentIndex = Math.max(0, hits.currentIndex - 1)
        Keys.onEscapePressed: text = ""
        onAccepted: if (s.found.length) hits.go(s.found[Math.max(0, hits.currentIndex)])
        Glyph { name: "search"; size: 15; color: Theme.quiet; x: 12; anchors.verticalCenter: parent.verticalCenter }
    }
    ListView {
        id: hits
        visible: search.text !== ""; x: 10; y: 56; width: side.width - 20; height: parent.height - y - 8; clip: true; model: s.found; spacing: 2; boundsBehavior: Flickable.StopAtBounds
        function go(r) { Shell.settingsRow = ""; Shell.settingsPage = r.page; if (!r.whole) Shell.settingsRow = r.title }
        delegate: Press {
            id: h
            required property var modelData
            required property int index
            readonly property bool on: hits.currentIndex === index
            width: hits.width; height: 46; label: modelData.title + ", in " + modelData.pageName; ringInside: true
            onClicked: { hits.currentIndex = index; hits.go(modelData) }
            Rectangle { anchors.fill: parent; radius: 7; color: h.on || h.hovered ? Theme.fill2 : "transparent" }
            Glyph { name: h.modelData.icon; size: 16; x: 10; anchors.verticalCenter: parent.verticalCenter }
            Column { x: 36; width: parent.width - 42; anchors.verticalCenter: parent.verticalCenter; T { text: h.modelData.title; font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight } T { text: h.modelData.whole ? "Page" : h.modelData.pageName; quiet: true; font.pixelSize: 12 } }
        }
        T { visible: hits.count === 0; text: "Nothing by that name."; quiet: true; x: 12; y: 8 }
    }
    Flickable {
        id: list
        visible: !hits.visible; x: 10; y: 56; width: side.width - 20; height: parent.height - y; contentHeight: names.implicitHeight + 16; clip: true; boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { contentItem: Rectangle { implicitWidth: 4; radius: 2; color: Theme.fill2 } }
        function follow(o) { const y = o.mapToItem(names, 0, 0).y; if (y < contentY) contentY = Math.max(0, y - 40); else if (y + o.height > contentY + height - 12) contentY = Math.min(Math.max(0, contentHeight - height), y + o.height - height + 60) }
        Column {
            id: names
            width: parent.width; spacing: 2
            Repeater {
                model: s.groups
                Column {
                    id: g
                    required property var modelData
                    readonly property var mine: modelData.pages.filter(p => s.pages.some(q => q.id === p.id))
                    width: names.width; spacing: 1; visible: mine.length > 0
                    T { visible: g.modelData.name; text: g.modelData.name; quiet: true; font.pixelSize: 13; topPadding: 12; bottomPadding: 5; leftPadding: 10 }
                    Repeater {
                        model: g.mine
                        Press {
                            id: n
                            required property var modelData
                            readonly property bool on: s.page.id === modelData.id
                            onOnChanged: if (on) Qt.callLater(list.follow, n)
                            Component.onCompleted: if (on) Qt.callLater(list.follow, n)
                            width: parent.width; height: modelData.id === "account" ? 54 : 33; label: modelData.name; ringInside: true
                            Accessible.role: Accessible.PageTab; Accessible.selected: on
                            onClicked: Shell.settingsPage = modelData.id
                            Rectangle { anchors.fill: parent; radius: 7; color: n.on ? Theme.on : n.hovered ? Theme.fill2 : "transparent" }
                            Glyph { visible: n.modelData.id !== "account"; name: n.modelData.icon; size: 17; x: 10; color: n.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                            T { visible: n.modelData.id !== "account"; text: n.label; x: 38; width: parent.width - 42; elide: Text.ElideRight; font.weight: n.on ? Font.DemiBold : Font.Normal; color: n.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                            Loader { active: n.modelData.id === "account"; anchors.fill: parent; sourceComponent: Item {
                                Rectangle { x: 9; width: 36; height: 36; radius: 18; color: n.on ? Qt.alpha(Theme.pickInk, .18) : Theme.fill2; anchors.verticalCenter: parent.verticalCenter; T { text: Account.displayName.slice(0, 1); font.pixelSize: 17; font.weight: Font.DemiBold; color: n.on ? Theme.pickInk : Theme.ink; anchors.centerIn: parent } }
                                Column { x: 56; width: parent.width - 62; anchors.verticalCenter: parent.verticalCenter; T { text: Account.displayName; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight; color: n.on ? Theme.pickInk : Theme.ink } T { text: "Founders Edition"; font.pixelSize: 12; color: n.on ? Theme.pickInk : Theme.quiet } } } }
                        }
                    }
                }
            }
        }
    }

    Flickable {
        id: flick
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom } clip: true
        contentHeight: sheet.height; boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { contentItem: Rectangle { implicitWidth: 6; radius: 3; color: Theme.fill2 } }
        // The control that has the keyboard stays in view.
        readonly property Item held: s.Window.activeFocusItem
        onHeldChanged: { let o = held; while (o && o !== sheet) o = o.parent; if (!o || !held.byKey && held.byKey !== undefined) return; const y = held.mapToItem(sheet, 0, 0).y; if (y < contentY + 20) contentY = Math.max(0, y - 60); else if (y + held.height > contentY + height - 20) contentY = Math.max(0, Math.min(contentHeight - height, y + held.height - height + 60)) }
        Item {
            id: sheet
            width: flick.width; height: page_.implicitHeight + 60
            Rectangle { id: mark; radius: 9; color: Qt.alpha(Theme.on, .28); opacity: 0; SequentialAnimation { id: glow; NumberAnimation { target: mark; property: "opacity"; to: 1; duration: Theme.quick } PauseAnimation { duration: 900 } NumberAnimation { target: mark; property: "opacity"; to: 0; duration: 500 } } }
            Column {
                id: page_
                x: Math.max(28, (parent.width - width) / 2); y: 18; width: Math.min(parent.width - 56, 720)
                Item {
                    width: parent.width; height: 50 * Math.max(1, Theme.text)
                    Row {
                        id: arrows
                        anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        component Arrow: Press { property string way; width: 30; height: 30; opacity: enabled ? 1 : .35; Rectangle { anchors.fill: parent; radius: 7; color: parent.hovered ? Theme.fill2 : "transparent" } Glyph { name: parent.way; size: 16; anchors.centerIn: parent } }
                        Arrow { way: "back"; label: "Back"; enabled: s.past.length > 0; onClicked: s.walk("past", "ahead") }
                        Arrow { way: "next"; label: "Forward"; enabled: s.ahead.length > 0; onClicked: s.walk("ahead", "past") }
                    }
                    T { text: s.page.name; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; anchors { left: arrows.right; leftMargin: 10; verticalCenter: parent.verticalCenter } Accessible.role: Accessible.Heading; Accessible.name: text }
                    // A page with `resets` lists the choices that go back to how bmcOS came.
                    Btn { visible: (body.item?.resets ?? []).length > 0; label: "Reset this page"; anchors { right: parent.right; verticalCenter: parent.verticalCenter } onClicked: ask.shown = true }
                }
                Loader { id: body; width: parent.width; source: s.page.file; onLoaded: { if ("host" in item) item.host = s; Qt.callLater(s.point) } }
            }
        }
    }
    Ask { id: ask; title: "Reset " + s.page.name + "?"; body: "Everything on this page goes back to how bmcOS came. Your files and passwords stay."; yes: "Reset"; onAnswered: ok => { shown = false; if (ok) { Pref.reset(body.item.resets); body.item.wasReset?.() } } }
    PicChooser { id: chooser; property var go; onPicked: paths => go?.(paths) }
    function choosePictures(many, go) { chooser.many = many; chooser.kinds = ["picture"]; chooser.ends = []; chooser.title = many ? "Choose pictures" : "Choose a picture"; chooser.yes = many ? "Add" : "Use"; chooser.go = go; chooser.open() }
    function chooseFile(title, ends, go) { chooser.many = false; chooser.ends = ends; chooser.title = title; chooser.yes = "Open"; chooser.go = go; chooser.open(Desk.home + "/Documents") }
}
