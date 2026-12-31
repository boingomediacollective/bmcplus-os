import QtQuick
import QtQuick.Controls.Basic
import BMC.System
import "hub.js" as Words
// BMC Hub: runs bmcplus.tv from the desktop.
FocusScope {
    id: hub
    property string page: Desk.load("hub/page", "home")
    property var form: null            // { kind, row, ... } while a form is open
    property string chosen             // the show that is open on the Shows page
    property string place              // the location that is open
    readonly property string title: "BMC Hub"
    readonly property bool narrow: width < 900
    property Item over: null           // the page under the mouse, named beside the icons when there is no room for names
    focus: true
    onPageChanged: Desk.save("hub/page", page)
    Component.onCompleted: HubData.load()
    onVisibleChanged: if (visible) HubData.load()
    Timer { interval: 60000; repeat: true; running: Session.signedIn && hub.Window.active && !hub.form; onTriggered: HubData.load() }
    Shortcut { sequences: ["F5", "Ctrl+R"]; onActivated: HubData.load() }
    // Ctrl and 1 to 9 switch pages.
    Repeater { model: Words.PAGES.slice(0, 9); Item { required property var modelData; required property int index; Shortcut { sequence: "Ctrl+" + (index + 1); enabled: !hub.form && !sure.shown && Session.signedIn; onActivated: hub.go(modelData.id) } } }

    function go(id) { page = id; place = "" }
    function show(id) { if (Words.PAGES.some(p => p.id === id)) go(id) }     // from Shell.openWith("hub", id)
    readonly property bool own: page === "talk"    // works without bmcplus.tv
    // Opens whatever a line on the dashboard is about.
    function open(t) {
        page = t.page
        if (t.page === "shows" && t.id) chosen = t.id
        const s = HubData.series.find(x => x.id === (t.id ?? ""))
        if (t.form === "episode") edit("episode", HubData.episodes.find(e => e.id === t.episode), s)
        else if (t.form === "title") edit("title", s)
        else if (t.form === "stream") edit("stream", HubData.streams.find(x => x.id === t.id))
    }
    function edit(kind, row, extra) { form = { kind: kind, row: row ?? null, extra: extra ?? null } }
    // A new message to someone: in Mail when bmcOS has it, otherwise the address is copied.
    function write(to) { if (Shell.app("mail")) Shell.open("mail", to); else if (Programs.has("brave")) Programs.start("brave", ["mailto:" + to]) }
    // Reel Book in a window of its own, without the browser around it.
    function reel() { if (Programs.has("brave")) Programs.start("brave", ["--app=https://production.bmcplus.tv/"]); else browse("https://production.bmcplus.tv/") }
    function browse(url) {
        if (!url) return
        if (Programs.has("brave")) Programs.start("brave", [url]); else Shell.notify("hub", "Brave isn’t in this version", url)
    }
    function confirm(title, body, yes, then) { sure.title = title; sure.body = body; sure.yes = yes; sure.then = then; sure.shown = true }
    property alias chooser: choose

    // ---- Not signed in ----
    Column {
        visible: !Session.signedIn; anchors.centerIn: parent; spacing: 8; width: Math.min(400, parent.width - 60)
        AppIcon { app: "hub"; size: 88; anchors.horizontalCenter: parent.horizontalCenter }
        T { text: "Sign in to run bmcplus.tv"; topPadding: 10; font.pixelSize: 24; font.weight: Font.DemiBold; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap }
        T { text: "BMC Hub uses the BMC+ account you use on the site."; quiet: true; font.pixelSize: 15; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; bottomPadding: 10 }
        Btn { label: "Sign in with BMC+"; main: true; big: true; focus: !Session.signedIn; anchors.horizontalCenter: parent.horizontalCenter; onClicked: Shell.signIn ? Shell.signIn() : Shell.open("settings", "account") }
    }

    // ---- Signed in ----
    Item {
        id: side
        visible: Session.signedIn; width: hub.narrow ? 64 : 208; height: parent.height
        Flickable {
            anchors { fill: parent; topMargin: 10; bottomMargin: hub.narrow ? 10 : 56 } clip: true; contentHeight: tabs.height + 6; boundsBehavior: Flickable.StopAtBounds
            Column {
                id: tabs
                x: 10; width: parent.width - 20; spacing: 2
                Repeater {
                    model: Words.PAGES
                    Column {
                        id: slot
                        required property var modelData
                        required property int index
                        readonly property string group: Words.GROUPS[modelData.group] ?? ""
                        readonly property bool opens: group !== "" && Words.PAGES[index - 1]?.group !== modelData.group
                        width: parent.width
                        Item { visible: slot.opens; width: 1; height: hub.narrow ? 13 : 32
                            T { visible: !hub.narrow; text: slot.group; quiet: true; font.pixelSize: 13; x: 10; anchors { bottom: parent.bottom; bottomMargin: 4 } }
                            Rectangle { visible: hub.narrow; width: slot.width; height: 1; y: 6; color: Theme.fill2 } }
                        Press {
                            id: tab
                            readonly property bool on: hub.page === slot.modelData.id
                            readonly property int badge: slot.modelData.id === "talk" ? Talk.unread : slot.modelData.badge ? slot.modelData.badge(HubData) : 0
                            width: parent.width; height: 36; radius: 8; label: slot.modelData.name; ringInside: true
                            Accessible.role: Accessible.PageTab; Accessible.checked: on
                            onClicked: hub.go(slot.modelData.id)
                            onHoveredChanged: if (hovered) hub.over = tab; else if (hub.over === tab) hub.over = null
                            Rectangle { anchors.fill: parent; radius: 8; color: tab.on ? Theme.on : tab.hovered ? Theme.fill2 : "transparent" }
                            Glyph { name: slot.modelData.icon; x: 12; size: 19; color: tab.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                            T { visible: !hub.narrow; text: tab.label; x: 43; font.pixelSize: 15; font.weight: Font.Medium; color: tab.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                            T { visible: tab.badge > 0 && !hub.narrow; text: tab.badge; quiet: !tab.on; color: tab.on ? Theme.pickInk : Theme.quiet; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } }
                            Rectangle { visible: tab.badge < 0 || (tab.badge > 0 && hub.narrow); width: 9; height: 9; radius: 5; color: tab.badge < 0 ? "#ff5d6c" : Theme.main; anchors { right: parent.right; rightMargin: hub.narrow ? 6 : 13; verticalCenter: parent.verticalCenter; verticalCenterOffset: hub.narrow ? -10 : 0 } }
                        }
                    }
                }
            }
        }
        Column {
            x: 10; width: parent.width - 20; spacing: 4; anchors { bottom: parent.bottom; bottomMargin: 12 }
            Btn { visible: !hub.narrow; label: "Open bmcplus.tv"; icon: "globe"; onClicked: hub.browse(Hub.site) }
        }
        Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Theme.fill2 }
    }
    Item {
        id: main
        visible: Session.signedIn; clip: true
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom }
        Rectangle {
            id: trouble
            visible: HubData.problem !== "" && !hub.own; width: parent.width; height: visible ? 44 : 0; color: Theme.fill
            T { x: 24; text: HubData.problem; width: parent.width - 150; elide: Text.ElideRight; color: Theme.error; anchors.verticalCenter: parent.verticalCenter }
            Btn { label: "Try again"; enabled: !HubData.asking; anchors { right: parent.right; rightMargin: 24; verticalCenter: parent.verticalCenter } onClicked: HubData.load() }
        }
        T { visible: !HubData.ready && HubData.asking && !hub.own; text: "Getting everything from bmcplus.tv…"; quiet: true; anchors.centerIn: parent }
        Loader {
            id: body
            anchors { fill: parent; topMargin: trouble.height }
            active: Session.signedIn && (HubData.ready || hub.own)
            source: (Words.PAGES.find(p => p.id === hub.page) ?? Words.PAGES[0]).file
            onLoaded: item.app = hub
        }
    }

    // ---- On top ----
    Rectangle {
        visible: hub.narrow && hub.over !== null; z: 50; x: side.width + 4; y: visible ? hub.over.mapToItem(hub, 0, 4).y : 0
        width: tip.width + 20; height: 28; radius: 7; color: Theme.solid; border.color: Theme.ring
        T { id: tip; text: hub.over?.label ?? ""; anchors.centerIn: parent }
    }
    Rectangle {
        id: note
        property var undo
        property bool bad: false
        visible: opacity > 0; opacity: 0; z: 60; radius: 11; color: Theme.light ? "#0a1c3a" : "#e6ebf4"
        width: Math.min(line.implicitWidth + (undo ? 110 : 36), main.width - 40); height: Math.max(44, line.implicitHeight + 24)
        x: side.width + (main.width - width) / 2; anchors { bottom: parent.bottom; bottomMargin: 20 }
        Behavior on opacity { NumberAnimation { duration: Theme.quick } }
        T { id: line; x: 18; width: parent.width - (note.undo ? 110 : 36); wrapMode: Text.WordWrap; color: Theme.light ? "#ffffff" : "#07101f"; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
        Press { solid: true; visible: !!note.undo; width: 64; height: 32; label: "Undo"; anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } onClicked: { const u = note.undo; note.undo = null; note.opacity = 0; u() }
            Rectangle { anchors.fill: parent; radius: 7; color: Theme.light ? Qt.rgba(1, 1, 1, .16) : Qt.rgba(0, 0, 0, .1) } T { text: "Undo"; color: line.color; font.weight: Font.DemiBold; anchors.centerIn: parent } }
        Timer { id: fade; interval: note.undo ? 9000 : note.bad ? 7000 : 3500; onTriggered: note.opacity = 0 }
        Accessible.role: Accessible.AlertMessage; Accessible.name: line.text
    }
    Connections { target: HubData; function onSaid(text, bad, undo) { line.text = text; note.bad = bad; note.undo = undo ?? null; note.opacity = 1; fade.restart() } }
    Connections { target: Session; function onChanged() { if (!Session.signedIn) { hub.form = null; hub.place = "" } } }
    Loader {
        id: sheet
        anchors.fill: parent; z: 70; focus: active; active: hub.form !== null && Session.signedIn
        sourceComponent: hub.form ? ({ title: title_, episode: episode_, upload: upload_, stream: stream_, script: script_, place: place_, premiere: premiere_, slide: slide_, row: row_, studio: studio_, news: news_, person: person_, invite: invite_, laptop: laptop_ })[hub.form.kind] : null
        onLoaded: { item.closed.connect(() => hub.form = null); item.forceActiveFocus() }
    }
    Component { id: title_; HubTitleForm { app: hub; row: hub.form.row; section: hub.form.extra ?? "Shows" } }
    Component { id: episode_; HubEpisodeForm { app: hub; row: hub.form.row; show: hub.form.extra } }
    Component { id: upload_; HubUploadForm { app: hub; files: hub.form.row ?? []; into: hub.form.extra ?? "" } }
    Component { id: stream_; HubStreamForm { app: hub; row: hub.form.row } }
    Component { id: script_; HubScriptForm { app: hub; row: hub.form.row } }
    Component { id: place_; HubPlaceForm { app: hub; row: hub.form.row } }
    Component { id: premiere_; HubPremiereForm { app: hub; episode: hub.form.row } }
    Component { id: slide_; HubSlideForm { app: hub; row: hub.form.row; show: hub.form.extra } }
    Component { id: row_; HubRowForm { app: hub; row: hub.form.row } }
    Component { id: studio_; HubStudioForm { app: hub; row: hub.form.row } }
    Component { id: news_; HubNewsForm { app: hub; row: hub.form.row } }
    Component { id: person_; HubPersonForm { app: hub; row: hub.form.row } }
    Component { id: invite_; HubInviteForm { app: hub } }
    Component { id: laptop_; HubLostForm { app: hub; row: hub.form.row; what: hub.form.extra } }
    HubChoose { id: choose }
    Ask { id: sure; property var then; z: 96; onAnswered: ok => { shown = false; if (ok) then() } }
}
