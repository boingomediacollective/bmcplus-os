import QtQuick
import QtQuick.Window
import BMC.System
// A normal window. The BMC+ title bar around it comes from the window manager.
Window {
    id: w
    required property string appId
    property string file
    property int key
    readonly property var app: Shell.app(appId)
    readonly property bool fills: (visibility === Window.Maximized || visibility === Window.FullScreen)
    title: body.item?.title || app.name
    color: Theme.solid
    readonly property var sizes: ({ settings: [1040, 700, 760], files: [940, 600, 620], text: [760, 560, 420], photos: [900, 620, 480], player: [860, 560, 480], calc: [320, 480, 280] })
    readonly property var room: app.size ?? sizes[appId] ?? [560, 380, 420]
    width: Math.min(room[0], Screen.width - 40); height: Math.min(room[1], Screen.height - 90)
    minimumWidth: room[2]; minimumHeight: 320
    visible: true
    onClosing: e => { if (body.item?.keepOpen?.()) e.accepted = false; else Shell.closed(key) }
    onActiveChanged: { if (active) { Shell.ownFront = app.name; Shell.latest[appId] = key } else if (Shell.ownFront === app.name) Shell.ownFront = "bmcOS"; settle() }
    onVisibilityChanged: settle()
    function settle() { if (active || (Shell.ownFilled && fillsLast)) { fillsLast = active && fills; Shell.ownFilled = fillsLast } }
    property bool fillsLast: false
    Component.onCompleted: { Desk.windowIcon(w, Theme.pic("icons/" + appId + ".png")); }
    // How a saved layout knows this window again.
    readonly property string holds: body.item?.path ?? body.item?.folder ?? w.file
    onTitleChanged: Layouts.own[key] = { app: appId, title: title, file: holds }
    onHoldsChanged: Layouts.own[key] = { app: appId, title: title, file: holds }
    Component.onDestruction: { delete Layouts.own[key]; if (fillsLast) Shell.ownFilled = false; if (Shell.ownFront === app?.name && !Shell.openApps.count) Shell.ownFront = "bmcOS" }
    Connections {
        target: Shell
        function onRaise(id, file) {
            if (id !== w.appId || Shell.current(id) !== w.key) return
            if (file) { body.item?.show?.(file); if (w.active) return }
            if (w.visibility === Window.Minimized) w.showNormal()
            else if (w.active) { w.showMinimized(); return }
            w.raise(); w.requestActivate()
        }
        function onShut(id) { if (id === w.appId) w.close() }
    }
    Shortcut { sequence: "Ctrl+W"; onActivated: w.close() }
    Spot {
        enabled: ["photos", "player", "text", "pdf", "calendar"].includes(w.appId); radius: 0; quietly: true
        act: files => {
            const fits = { photos: ["picture"], player: ["video", "sound"], text: ["text"], pdf: ["pdf"], calendar: ["calendar"] }[w.appId], p = Files.locals(files).find(f => fits.includes(Files.kindAt(f)))
            if (p) Shell.openWith(w.appId, p)
            else Shell.notify("info", w.app.name, "This app can’t open that kind of file.")
        }
    }
    Loader {
        id: body
        anchors.fill: parent; focus: true
        // An app with `page` in Shell.apps lives in its own file; the rest are listed here.
        Component.onCompleted: if (w.app.page) setSource(w.app.page); else sourceComponent = ({ settings: settings, trash: trash, files: files, text: text, photos: photos, player: player, calc: calc })[w.appId] ?? later
        onLoaded: if (w.file) item.show?.(w.file)
        Connections { target: body.item; ignoreUnknownSignals: true; function onDone() { Shell.closed(w.key) } }
    }
    Component { id: files; FilesApp {} }
    Component { id: text; TextApp {} }
    Component { id: photos; PhotosApp {} }
    Component { id: player; PlayerApp {} }
    Component { id: calc; CalcApp {} }
    Component { id: settings; Settings {} }
    Component {
        id: later
        Item {
            Column {
                anchors.centerIn: parent; spacing: 8; width: Math.min(380, parent.width - 60)
                AppIcon { app: w.appId; size: 88; anchors.horizontalCenter: parent.horizontalCenter }
                T { text: w.app.name; topPadding: 10; font.pixelSize: 24; font.weight: Font.DemiBold; anchors.horizontalCenter: parent.horizontalCenter }
                T { text: w.app.later ?? ""; quiet: true; width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 15 }
                Rectangle { width: wt.implicitWidth + 24; height: 28; radius: 14; color: Theme.fill2; anchors.horizontalCenter: parent.horizontalCenter; T { id: wt; text: w.app.when ?? ""; font.pixelSize: 13; font.weight: Font.Medium; anchors.centerIn: parent } }
            }
        }
    }
    Component {
        id: trash
        Item {
            T { visible: Files.trashed.length === 0; text: "The trash is empty."; quiet: true; anchors.centerIn: parent }
            ListView {
                anchors { fill: parent; margins: 14; bottomMargin: 60 } clip: true; model: Files.trashed
                delegate: Item {
                    id: tr
                    required property var modelData
                    width: ListView.view.width; height: 46
                    AppIcon { app: "files"; bare: true; size: 30; x: 6; visible: tr.modelData.folder; anchors.verticalCenter: parent.verticalCenter }
                    T { text: Shell.shown(tr.modelData.name); x: 48; width: parent.width - 160; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                    Btn { label: "Put back"; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter } onClicked: Files.putBack(tr.modelData.name) }
                }
            }
            Btn { visible: Files.trashed.length > 0; label: "Empty trash"; icon: "trash"; anchors { right: parent.right; bottom: parent.bottom; margins: 16 } onClicked: sure.shown = true }
            Ask { id: sure; title: "Empty the trash?"; body: Files.trashed.length + (Files.trashed.length === 1 ? " item goes" : " items go") + " away for good."; yes: "Empty it"; onAnswered: ok => { shown = false; if (ok) { Files.emptyTrash(); Audio.play("trash") } } }
        }
    }
}
