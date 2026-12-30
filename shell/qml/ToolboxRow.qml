import QtQuick
import BMC.System
import "catalog.js" as Catalog
// One app you can get: what it is, and a button that turns into its progress.
Item {
    id: r
    required property var app              // {id, name, about, pic or icon}
    readonly property var mine: Programs.installed.find(a => a.flatpak === app.id && a.main) ?? null
    readonly property string own: app.id === "com.obsproject.Studio" ? "obs" : ""     // may already come with bmcOS
    readonly property string openId: mine ? mine.id : own && Programs.has(own) ? own : ""
    readonly property var job: Toolbox.jobs[app.id] ?? null
    readonly property string state_: job?.state ?? ""
    signal offer(point at)
    TapHandler { acceptedButtons: Qt.RightButton; enabled: r.openId !== ""; onTapped: r.offer(point.position) }
    height: Math.max(64, words.implicitHeight + 22)
    Image {
        id: im
        width: 38; height: 38; anchors.verticalCenter: parent.verticalCenter; sourceSize: Qt.size(76, 76); asynchronous: true; smooth: true
        source: r.app.pic ? Theme.pic("icons/" + r.app.pic + ".png") : r.app.icon ?? ""
        Rectangle { visible: im.status !== Image.Ready; anchors.fill: parent; radius: 9; color: Theme.fill2; T { anchors.centerIn: parent; text: r.app.name.charAt(0).toUpperCase(); font.pixelSize: 17; font.weight: Font.DemiBold } }
    }
    Column {
        id: words
        x: 52; width: parent.width - x - ctl.width - 14; anchors.verticalCenter: parent.verticalCenter; spacing: 2
        T { text: r.app.name; font.pixelSize: 15; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
        T {
            width: parent.width; font.pixelSize: 13; quiet: r.state_ !== "failed"; color: r.state_ === "failed" ? Theme.error : Theme.quiet
            wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
            text: r.state_ === "failed" ? Catalog.trouble(r.job, Toolbox.room) : r.state_ === "checking" ? "Checking its size…" : r.state_ === "waiting" ? "Waiting for the app before it" : r.app.about
        }
    }
    Item {
        id: ctl
        width: 84; height: 32; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        Btn {
            visible: !r.state_ || r.state_ === "failed"
            anchors.fill: parent
            label: r.state_ === "failed" ? "Try again" : r.openId ? "Open" : "Get"
            Accessible.name: label + ", " + r.app.name
            onClicked: r.openId ? Shell.open(r.openId) : Toolbox.check(r.app.id)
        }
        Press {
            id: stop
            visible: ["checking", "waiting", "working"].includes(r.state_)
            anchors.fill: parent; label: "Stop installing " + r.app.name
            onClicked: Toolbox.stop(r.app.id)
            Rectangle {
                anchors.fill: parent; radius: 7; color: Theme.fill2; clip: true
                Rectangle { height: parent.height; radius: 7; color: Theme.on; width: r.state_ === "working" ? Math.max(8, parent.width * (r.job?.part ?? 0)) : 0; Behavior on width { NumberAnimation { duration: Theme.quick } } }
            }
            T { anchors.centerIn: parent; text: stop.hovered || stop.byKey ? "Stop" : r.state_ === "working" ? Math.round((r.job?.part ?? 0) * 100) + "%" : "…"; font.weight: Font.Medium }
        }
    }
}
