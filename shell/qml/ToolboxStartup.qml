import QtQuick
import BMC.System
// What opens by itself. The same choices as in Settings, Apps.
Column {
    id: s
    property var box
    readonly property var apps: Shell.apps.filter(a => a.id !== "trash" && (Shell.here(a.id) || Pref.startApps.includes(a.id)))
    readonly property int cols: width > 620 ? 2 : 1
    Component.onCompleted: Machine.readStart()
    Item {
        width: parent.width; height: 36
        T { text: "Startup"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; anchors.verticalCenter: parent.verticalCenter }
        Row {
            visible: Machine.startTime !== ""; spacing: 7; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            T { text: "The last start took"; quiet: true } T { text: Machine.startTime; font.weight: Font.DemiBold }
        }
    }
    T { topPadding: 8; bottomPadding: 14; width: parent.width; wrapMode: Text.WordWrap; quiet: true
        text: Pref.startApps.length ? "The apps you turn on open by themselves when bmcOS starts. Each one uses memory from then on." : "Nothing opens by itself. Turn on the apps you want ready when bmcOS starts." }
    Grid {
        id: g
        width: parent.width; columns: s.cols; columnSpacing: 32
        Repeater {
            model: s.apps
            Item {
                id: r
                required property var modelData
                required property int index
                width: (g.width - 32 * (s.cols - 1)) / s.cols; height: 52
                Rectangle { visible: r.index >= s.cols; width: parent.width; height: 1; color: Theme.fill2 }
                AppIcon { app: r.modelData.id; size: 30; anchors.verticalCenter: parent.verticalCenter }
                T { x: 44; width: parent.width - x - 54; text: r.modelData.name; font.weight: Font.Medium; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                Switch { label: "Open " + r.modelData.name + " when bmcOS starts"; on: Pref.startApps.includes(r.modelData.id); anchors { right: parent.right; verticalCenter: parent.verticalCenter } onFlipped: Pref.startApps = Shell.flip(Pref.startApps, r.modelData.id) }
            }
        }
    }
}
