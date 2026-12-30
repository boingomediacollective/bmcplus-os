import QtQuick
import BMC.System
import "catalog.js" as Catalog
// BMC+ Toolbox: apps, where power goes, motion, what opens by itself, and making room. Look, motion and power mode are the same choices as in Settings.
Item {
    id: box
    property string page: Shell.toolboxPage
    readonly property var pages: [["get", "Get apps", "down"], ["yours", "Your apps", "grid"], ["power", "Power", "sliders"], ["motion", "Motion", "motion"], ["startup", "Startup", "rocket"], ["clean", "Clean up", "disk"]].concat(Shell.gaming ? [["games", "Gaming", "game"]] : [])
    property var asking: null
    readonly property bool keeps: Toolbox.place === "disk" || Toolbox.place === "kept"

    function go(p) { Shell.toolboxPage = p; view.contentY = 0 }
    function app(id) { return Catalog.all.find(a => a.id === id) ?? Toolbox.found.find(a => a.id === id) ?? Programs.installed.find(a => a.flatpak === id) }
    // The right click on an app: the desktop and the dock.
    function offer(id, from, at) { if (id) menu.show([{ name: "Open", icon: "up", go: () => Shell.open(id) }, { line: true }].concat(Shell.appRows(id)), from.mapToItem(box, at.x, at.y)) }
    Pop { id: menu }
    Component.onCompleted: Toolbox.refresh()
    Component.onDestruction: Toolbox.search = ""

    Connections {
        target: Toolbox
        function onChecked(id, download, need, fits) {
            if (!fits) return
            // A small app that stays needs no question.
            if (box.keeps && need < 1e9) Toolbox.install(id)
            else box.asking = { id: id, title: "Install " + (box.app(id)?.name ?? "this app") + "?",
                body: "It takes " + Catalog.size(need) + ", and you have room for " + Catalog.size(Toolbox.room) + "." + (box.keeps ? "" : " You’re running from the USB, so it’s gone when you turn the laptop off."),
                yes: "Install", go: () => Toolbox.install(id) }
        }
    }

    Rectangle { id: side; width: 208; height: parent.height; color: Theme.fill; Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Theme.fill2 } }
    Column {
        x: 10; y: 12; width: side.width - 20; spacing: 2
        Repeater {
            model: box.pages
            Press {
                id: n
                required property var modelData
                readonly property bool on: box.page === modelData[0]
                width: parent.width; height: 34; label: modelData[1]; ringInside: true
                Accessible.role: Accessible.PageTab; Accessible.selected: on
                onClicked: box.go(modelData[0])
                Rectangle { anchors.fill: parent; radius: 7; color: n.on ? Theme.on : n.hovered ? Theme.fill2 : "transparent" }
                Row { x: 10; spacing: 11; anchors.verticalCenter: parent.verticalCenter
                    Glyph { name: n.modelData[2]; size: 17; color: n.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                    T { text: n.label; font.weight: n.on ? Font.DemiBold : Font.Normal; color: n.on ? Theme.pickInk : Theme.ink } }
            }
        }
    }
    Column {
        visible: Toolbox.ready
        x: 20; width: side.width - 40; spacing: 3
        anchors { bottom: parent.bottom; bottomMargin: 18 }
        T { text: "Room for apps"; quiet: true; font.pixelSize: 13 }
        T { text: Catalog.size(Toolbox.room); font.pixelSize: 20; font.weight: Font.DemiBold; font.letterSpacing: -.3 }
        T { visible: !box.keeps; topPadding: 3; width: parent.width; wrapMode: Text.WordWrap; quiet: true; font.pixelSize: 13; text: "On the USB, apps last until you turn the laptop off." }
    }

    Flickable {
        id: view
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom } clip: true
        contentHeight: page.implicitHeight + 52; boundsBehavior: Flickable.StopAtBounds
        Column {
            id: page
            x: 28; y: 22; width: parent.width - 56
            Loader {
                width: parent.width
                source: ({ get: "ToolboxGet.qml", yours: "ToolboxYours.qml", power: "ToolboxPower.qml", motion: "ToolboxMotion.qml", startup: "ToolboxStartup.qml", clean: "ToolboxClean.qml", games: "ToolboxGames.qml" })[box.page] ?? ""
                onLoaded: item.box = box
            }
        }
    }
    Ask {
        shown: box.asking !== null
        title: box.asking?.title ?? ""; body: box.asking?.body ?? ""; yes: box.asking?.yes ?? "OK"
        onAnswered: ok => { const a = box.asking; box.asking = null; if (ok) a.go() }
    }
}
