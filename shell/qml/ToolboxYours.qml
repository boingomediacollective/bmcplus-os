import QtQuick
import BMC.System
import "catalog.js" as Catalog
Column {
    id: yours
    property var box
    readonly property var apps: Programs.installed.filter(a => a.main)
    readonly property var job: Toolbox.jobs["update"] ?? null
    readonly property var windows: typeof Windows === "undefined" ? null : Windows
    property string said
    Connections { target: Toolbox; function onUpdated(any) { yours.said = any ? "Your apps are up to date now." : "Everything is already up to date." } }

    Item {
        width: parent.width; height: 36
        T { text: "Your apps"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; anchors.verticalCenter: parent.verticalCenter }
        Btn {
            visible: yours.apps.some(a => a.flatpak); anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            readonly property bool busy: yours.job && yours.job.state !== "failed"
            label: busy ? (yours.job.part ? "Updating, " + Math.round(yours.job.part * 100) + "%" : "Checking…") : "Update all"
            onClicked: { yours.said = ""; busy ? Toolbox.stop("update") : Toolbox.update() }
        }
    }
    T { visible: text !== ""; topPadding: 8; width: parent.width; wrapMode: Text.WordWrap; quiet: yours.job?.state !== "failed"; color: yours.job?.state === "failed" ? Theme.error : Theme.quiet; text: yours.job?.state === "failed" ? Catalog.trouble(yours.job, Toolbox.room) : yours.said }
    Item { width: 1; height: 12 }
    Column {
        visible: yours.apps.length === 0; spacing: 12; width: parent.width
        T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "Apps you add show up here, where you can update or remove them. bmcOS starts without any extras." }
        Btn { main: true; label: "Get apps"; onClicked: yours.box.go("get") }
    }
    Repeater {
        model: yours.apps
        Item {
            id: r
            required property var modelData
            required property int index
            readonly property string jobId: modelData.flatpak || modelData.file
            readonly property var job: Toolbox.jobs[jobId] ?? null
            readonly property bool going: job?.state === "removing"
            width: yours.width; height: 64; opacity: going ? .5 : 1
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: yours.box.offer(r.modelData.id, r, point.position) }
            Rectangle { visible: r.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
            AppIcon { app: r.modelData.id; size: 38; anchors.verticalCenter: parent.verticalCenter }
            Column {
                x: 52; width: parent.width - x - acts.width - 14; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                T { text: r.modelData.name; font.pixelSize: 15; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
                T { quiet: true; font.pixelSize: 13; text: r.going ? "Removing…" : r.job?.state === "failed" ? "It couldn’t be removed. Close it and try again." : r.modelData.windows ? "Windows program" : Toolbox.sizes[r.modelData.flatpak] ? Catalog.size(Toolbox.sizes[r.modelData.flatpak]) : "" }
            }
            Row {
                id: acts
                visible: !r.going; spacing: 8; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                Btn { visible: yours.width > 560 && !Shell.docked.includes(r.modelData.id); label: "Add to dock"; Accessible.name: "Add " + r.modelData.name + " to the dock"; onClicked: Shell.dockIn(r.modelData.id) }
                IconBtn { id: dots; icon: "more"; label: "Desktop and dock, " + r.modelData.name; anchors.verticalCenter: parent.verticalCenter; onClicked: yours.box.offer(r.modelData.id, dots, Qt.point(0, dots.height + 4)) }
                Btn { label: "Open"; Accessible.name: "Open " + r.modelData.name; onClicked: Shell.open(r.modelData.id) }
                Btn {
                    visible: r.modelData.flatpak !== "" || (r.modelData.windows !== "" && yours.windows !== null)
                    label: "Remove"; Accessible.name: "Remove " + r.modelData.name
                    onClicked: {
                        const m = r.modelData
                        yours.box.asking = { title: "Remove " + m.name + "?", yes: "Remove",
                            body: m.windows ? "The program and everything it kept in its own space go away." : "The app goes away. Files you made with it stay, and so do its settings in case you want it back.",
                            go: () => m.windows ? yours.windows.remove(m.file) : Toolbox.remove(m.flatpak) }
                    }
                }
            }
        }
    }
}
