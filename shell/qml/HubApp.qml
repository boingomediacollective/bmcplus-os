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
    focus: true
    onPageChanged: Desk.save("hub/page", page)
    Component.onCompleted: HubData.load()
    onVisibleChanged: if (visible) HubData.load()
    Timer { interval: 60000; repeat: true; running: Session.signedIn && hub.Window.active && !hub.form; onTriggered: HubData.load() }
    Shortcut { sequences: ["F5", "Ctrl+R"]; onActivated: HubData.load() }
    // Ctrl and 1 to 6 switch pages.
    Repeater { model: Words.PAGES; Item { required property var modelData; required property int index; Shortcut { sequence: "Ctrl+" + (index + 1); enabled: !hub.form && Session.signedIn; onActivated: hub.go(modelData.id) } } }

    function go(id) { page = id; place = "" }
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
        Btn { label: "Sign in with BMC+"; main: true; big: true; focus: true; anchors.horizontalCenter: parent.horizontalCenter; onClicked: Shell.signIn ? Shell.signIn() : Shell.open("settings", "account") }
    }

    // ---- Signed in ----
    Item {
        id: side
        visible: Session.signedIn; width: hub.narrow ? 64 : 208; height: parent.height
        Column {
            x: 10; y: 14; width: parent.width - 20; spacing: 4
            T { visible: !hub.narrow; text: "bmcplus.tv"; quiet: true; font.pixelSize: 13; leftPadding: 10; bottomPadding: 4 }
            Repeater {
                model: Words.PAGES
                Press {
                    id: tab
                    required property var modelData
                    readonly property bool on: hub.page === modelData.id
                    readonly property int badge: modelData.id === "uploads" ? HubData.uploads.filter(u => u.state !== "done").length : 0
                    width: parent.width; height: 38; radius: 8; label: modelData.name; ringInside: true
                    Accessible.role: Accessible.PageTab; Accessible.checked: on
                    onClicked: hub.go(modelData.id)
                    Rectangle { anchors.fill: parent; radius: 8; color: tab.on ? Theme.on : tab.hovered ? Theme.fill2 : "transparent" }
                    Glyph { name: tab.modelData.icon; x: 12; size: 19; color: tab.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                    T { visible: !hub.narrow; text: tab.label; x: 43; font.pixelSize: 15; font.weight: Font.Medium; color: tab.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                    T { visible: tab.badge > 0 && !hub.narrow; text: tab.badge; quiet: !tab.on; color: tab.on ? Theme.pickInk : Theme.quiet; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } }
                    Rectangle { visible: tab.modelData.id === "live" && HubData.onAir.length > 0; width: 9; height: 9; radius: 5; color: "#ff5d6c"; anchors { right: parent.right; rightMargin: hub.narrow ? 6 : 13; verticalCenter: parent.verticalCenter; verticalCenterOffset: hub.narrow ? -10 : 0 } }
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
            visible: HubData.problem !== ""; width: parent.width; height: visible ? 44 : 0; color: Theme.fill
            T { x: 24; text: HubData.problem; width: parent.width - 150; elide: Text.ElideRight; color: Theme.error; anchors.verticalCenter: parent.verticalCenter }
            Btn { label: "Try again"; enabled: !HubData.asking; anchors { right: parent.right; rightMargin: 24; verticalCenter: parent.verticalCenter } onClicked: HubData.load() }
        }
        T { visible: !HubData.ready && HubData.asking; text: "Getting everything from bmcplus.tv…"; quiet: true; anchors.centerIn: parent }
        Loader {
            id: body
            anchors { fill: parent; topMargin: trouble.height }
            active: Session.signedIn && HubData.ready
            source: ({ home: "HubHome.qml", shows: "HubShows.qml", uploads: "HubUploads.qml", live: "HubLive.qml", scripts: "HubScripts.qml", places: "HubPlaces.qml" })[hub.page] ?? "HubHome.qml"
            onLoaded: item.app = hub
        }
    }

    // ---- On top ----
    Rectangle {
        id: note
        property var undo
        property bool bad: false
        visible: opacity > 0; opacity: 0; z: 60; radius: 11; color: Theme.light ? "#0a1c3a" : "#e6ebf4"
        width: Math.min(line.implicitWidth + (undo ? 110 : 36), main.width - 40); height: Math.max(44, line.implicitHeight + 24)
        x: side.width + (main.width - width) / 2; anchors { bottom: parent.bottom; bottomMargin: 20 }
        Behavior on opacity { NumberAnimation { duration: Theme.quick } }
        T { id: line; x: 18; width: parent.width - (note.undo ? 110 : 36); wrapMode: Text.WordWrap; color: Theme.light ? "#ffffff" : "#07101f"; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
        Press { visible: !!note.undo; width: 64; height: 32; label: "Undo"; anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } onClicked: { const u = note.undo; note.undo = null; note.opacity = 0; u() }
            Rectangle { anchors.fill: parent; radius: 7; color: Theme.light ? Qt.rgba(1, 1, 1, .16) : Qt.rgba(0, 0, 0, .1) } T { text: "Undo"; color: line.color; font.weight: Font.DemiBold; anchors.centerIn: parent } }
        Timer { id: fade; interval: note.undo ? 9000 : note.bad ? 7000 : 3500; onTriggered: note.opacity = 0 }
        Accessible.role: Accessible.AlertMessage; Accessible.name: line.text
    }
    Connections { target: HubData; function onSaid(text, bad, undo) { line.text = text; note.bad = bad; note.undo = undo ?? null; note.opacity = 1; fade.restart() } }
    Connections { target: Session; function onChanged() { if (!Session.signedIn) { hub.form = null; hub.place = "" } } }
    Loader {
        id: sheet
        anchors.fill: parent; z: 70; focus: active; active: hub.form !== null && Session.signedIn
        sourceComponent: hub.form ? ({ title: title_, episode: episode_, upload: upload_, stream: stream_, script: script_, place: place_, premiere: premiere_ })[hub.form.kind] : null
        onLoaded: { item.closed.connect(() => hub.form = null); item.forceActiveFocus() }
    }
    Component { id: title_; HubTitleForm { app: hub; row: hub.form.row; section: hub.form.extra ?? "Shows" } }
    Component { id: episode_; HubEpisodeForm { app: hub; row: hub.form.row; show: hub.form.extra } }
    Component { id: upload_; HubUploadForm { app: hub; files: hub.form.row ?? []; into: hub.form.extra ?? "" } }
    Component { id: stream_; HubStreamForm { app: hub; row: hub.form.row } }
    Component { id: script_; HubScriptForm { app: hub; row: hub.form.row } }
    Component { id: place_; HubPlaceForm { app: hub; row: hub.form.row } }
    Component { id: premiere_; HubPremiereForm { app: hub; episode: hub.form.row } }
    HubChoose { id: choose }
    Ask { id: sure; property var then; z: 96; onAnswered: ok => { shown = false; if (ok) then() } }
}
