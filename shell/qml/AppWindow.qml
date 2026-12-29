import QtQuick
import QtQuick.Window
import BMC.System
// A normal window. The BMC+ title bar around it comes from the window manager.
Window {
    id: w
    required property string appId
    readonly property var app: Shell.app(appId)
    readonly property bool fills: (visibility === Window.Maximized || visibility === Window.FullScreen)
    title: app.name
    color: Theme.solid
    width: appId === "settings" ? 900 : 560; height: appId === "settings" ? 590 : 380
    minimumWidth: appId === "settings" ? 700 : 420; minimumHeight: 320
    visible: true
    onClosing: Shell.closed(appId)
    onActiveChanged: { if (active) Shell.frontName = app.name; else if (Shell.frontName === app.name) Shell.frontName = "BMC+ OS"; settle() }
    onVisibilityChanged: settle()
    function settle() { if (active || (Shell.filled && fillsLast)) { fillsLast = active && fills; Shell.filled = fillsLast } }
    property bool fillsLast: false
    Component.onCompleted: { Desk.windowIcon(w, Theme.pic("icons/" + appId + ".png")); Audio.play("open") }
    Component.onDestruction: if (fillsLast) Shell.filled = false
    Connections {
        target: Shell
        function onRaise(id) {
            if (id !== w.appId) return
            if (w.visibility === Window.Minimized) w.showNormal()
            else if (w.active) { w.showMinimized(); return }
            w.raise(); w.requestActivate()
        }
    }
    Shortcut { sequence: "Ctrl+W"; onActivated: w.close() }
    Loader { anchors.fill: parent; focus: true; sourceComponent: w.appId === "settings" ? settings : w.appId === "trash" ? trash : later }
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
                    T { text: tr.modelData.name; x: 48; width: parent.width - 160; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                    Btn { label: "Put back"; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter } onClicked: Files.putBack(tr.modelData.name) }
                }
            }
            Btn { visible: Files.trashed.length > 0; label: "Empty trash"; icon: "trash"; anchors { right: parent.right; bottom: parent.bottom; margins: 16 } onClicked: { Files.emptyTrash(); Audio.play("trash") } }
        }
    }
}
