import QtQuick
import BMC.System
// The background. It drifts slowly in the full look and rests on battery or while a window fills the screen.
Item {
    id: w
    property bool drifts: true
    clip: true
    Rectangle { anchors.fill: parent; color: "#04070f" }
    Image {
        id: old
        anchors.fill: parent; fillMode: Image.PreserveAspectCrop; asynchronous: true
    }
    Image {
        id: pic
        anchors.fill: parent; fillMode: Image.PreserveAspectCrop; asynchronous: true
        source: Theme.pic("walls/" + Shell.wall + ".jpg")
        scale: 1.02
        onStatusChanged: if (status === Image.Ready) { fade.restart() }
        NumberAnimation { id: fade; target: pic; property: "opacity"; from: 0; to: 1; duration: Theme.slow; onFinished: old.source = pic.source }
    }
    SequentialAnimation {
        id: drift
        loops: Animation.Infinite
        running: w.drifts && Theme.full && Shell.moving
        paused: running && (Shell.filled || (Sys.hasBattery && !Sys.charging) || Sys.mode === "render" || Sys.mode === "live")
        ParallelAnimation {
            NumberAnimation { target: pic; property: "scale"; from: 1.02; to: 1.1; duration: 45000; easing.type: Easing.InOutSine }
            NumberAnimation { target: pic; property: "rotation"; from: 0; to: -1.2; duration: 45000; easing.type: Easing.InOutSine }
        }
        ParallelAnimation {
            NumberAnimation { target: pic; property: "scale"; to: 1.02; duration: 45000; easing.type: Easing.InOutSine }
            NumberAnimation { target: pic; property: "rotation"; to: 0; duration: 45000; easing.type: Easing.InOutSine }
        }
    }
}
