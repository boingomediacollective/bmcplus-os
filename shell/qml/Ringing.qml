import QtQuick
import QtQuick.Window
import QtMultimedia
import org.kde.layershell as LayerShell
import BMC.System
// What rings, over everything, until somebody stops it. The lock screen has its own Stop button for the same thing.
Window {
    id: w
    readonly property var what: Alarms.ringing
    readonly property bool on: what.kind !== undefined
    visible: on && Shell.inside; color: "transparent"; title: "Alarm"
    width: 400; height: 176
    LayerShell.Window.scope: "dock"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop
    LayerShell.Window.margins.top: 14
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    Glass {
        anchors { fill: parent; margins: 2 } radius: 18; tint: Theme.panel; live: true
        Rectangle { x: 22; y: 22; width: 46; height: 46; radius: 23; color: Theme.on; Glyph { name: w.what.kind === "reminder" ? "calendar" : w.what.kind === "timer" ? "timer" : "alarm"; size: 24; color: Theme.pickInk; anchors.centerIn: parent } }
        Column { x: 84; y: 20; width: parent.width - 104; spacing: 3
            T { text: w.what.title ?? ""; font.pixelSize: 20; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
            T { text: w.what.at ? Qt.formatTime(new Date(w.what.at), Shell.clock24 ? "HH:mm" : "h:mm AP") : ""; quiet: true; font.pixelSize: 15 } }
        Row { spacing: 8; anchors { right: parent.right; bottom: parent.bottom; margins: 20 }
            Btn { big: true; label: "Snooze 9 min"; onClicked: Alarms.snooze() }
            Btn { big: true; main: true; label: "Stop"; onClicked: Alarms.stop() } }
    }
    // A reminder says it once. Alarms and timers repeat, and give up after ten minutes.
    Loader {
        active: w.on && w.what.kind !== "reminder"
        sourceComponent: Item {
            property real loud: .35
            MediaPlayer { id: mp; source: Desk.fileUrl(Theme.pic("sounds/live.flac")); audioOutput: AudioOutput { volume: loud } loops: 1; onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia) again.start() }
            Timer { id: again; interval: 900; onTriggered: { loud = Math.min(1, loud + .13); mp.position = 0; mp.play() } }
            Component.onCompleted: mp.play()
        }
    }
    Timer { running: w.on; interval: 600000; onTriggered: Alarms.stop() }
    onOnChanged: if (on && what.kind === "reminder") Audio.play("notify")
    Connections { target: Alarms; function onMissed(title, at) { Shell.notify("alarm", title, "This was at " + Qt.formatDateTime(at, Shell.clock24 ? "HH:mm" : "h:mm AP") + ", while the laptop was off or asleep.") } }
}
