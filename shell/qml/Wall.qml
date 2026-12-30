import QtQuick
import QtQuick.Effects
import BMC.System
// The background. It drifts slowly in the full look and rests on battery or while a window fills the screen.
Item {
    id: w
    property bool drifts: true
    property string wall: Shell.wall
    readonly property bool own: wall === "own" && Pref.ownWall !== ""
    readonly property bool plain: wall === "plain"
    readonly property int fits: own ? ({ fill: Image.PreserveAspectCrop, fit: Image.PreserveAspectFit, center: Image.Pad })[Pref.wallFit] : Image.PreserveAspectCrop
    readonly property bool changed: Pref.wallBlur > 0 || Pref.wallColor !== 100
    clip: true
    Rectangle { anchors.fill: parent; color: w.plain || w.own ? Pref.plainColor : "#04070f" }
    Item {
        id: art
        anchors.fill: parent; visible: !w.plain
        layer.enabled: w.changed
        layer.effect: MultiEffect { autoPaddingEnabled: false; blurEnabled: Pref.wallBlur > 0; blur: 1; blurMax: Math.max(2, Pref.wallBlur * 1.6); saturation: Pref.wallColor / 100 - 1 }
        Image {
            id: old
            anchors.fill: parent; fillMode: pic.fillMode; asynchronous: true; visible: pic.opacity < 1
        }
        Image {
            id: pic
            anchors.fill: parent; fillMode: w.fits; asynchronous: true; autoTransform: true
            source: w.plain ? "" : w.own ? Desk.fileUrl(Pref.ownWall) : Theme.pic("walls/" + (w.wall === "own" ? "dark" : w.wall) + ".jpg")
            scale: w.fits === Image.PreserveAspectCrop ? 1.02 : 1
            onStatusChanged: if (status === Image.Ready) fade.restart()
            NumberAnimation { id: fade; target: pic; property: "opacity"; from: 0; to: 1; duration: Theme.slow; onFinished: old.source = pic.source }
        }
    }
    Rectangle { visible: Pref.wallDim > 0; anchors.fill: parent; color: "black"; opacity: Pref.wallDim / 100 }
    SequentialAnimation {
        id: drift
        loops: Animation.Infinite
        running: w.drifts && Theme.full && Shell.moving && !w.plain && w.fits === Image.PreserveAspectCrop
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
