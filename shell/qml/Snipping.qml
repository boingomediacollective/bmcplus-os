import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import BMC.System
// The chooser, the countdown and the frame around what is being recorded.
Parts {
    id: s
    property string picture
    property var what: null             // chosen, waiting to start
    property int left: 0
    property var live: null             // the area being recorded

    function start(w) {
        what = w; picture = ""; Capture.forget()
        left = Shell.snipVideo ? Shell.snipCount : Shell.snipWait
        left > 0 ? tick.restart() : shutter.restart()
    }
    function cancel() { if (!what) return false; what = null; tick.stop(); shutter.stop(); left = 0; return true }
    function go() {
        const w = what; what = null
        if (Shell.snipVideo) { live = w.w ? w : null; Capture.record(w, Shell.recSound, Shell.recMic) }
        else if (w.window) Capture.window(w.window)
        else if (w.w) Capture.part(w.x, w.y, w.w, w.h)
        else Capture.screen(false)
    }
    Timer { id: tick; interval: 1000; repeat: true; onTriggered: if (--s.left <= 0) { stop(); shutter.restart() } }
    Timer { id: shutter; interval: 200; onTriggered: s.go() }      // the chooser and the number are off the screen by then
    Connections {
        target: Capture
        function onChoosing(file) { s.picture = file }
        function onChanged() { if (!Capture.recording) s.live = null }
    }
    Connections { target: Shell; function onUnsnip() { s.cancel() } }
    Binding { target: Shell; property: "snipping"; value: s.what !== null }

    Window {
        id: chooser
        visible: s.picture !== "" && Shell.inside; color: "transparent"; title: "Capture"
        width: Screen.width; height: Screen.height
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityExclusive
        onVisibleChanged: if (!visible && s.picture) { s.picture = ""; Capture.forget() }
        Loader {
            anchors.fill: parent; active: s.picture !== ""; focus: true
            sourceComponent: Snip {
                picture: s.picture
                windows: Programs.windows().map(w => Object.assign({}, w, { x: w.x - chooser.screen.virtualX, y: w.y - chooser.screen.virtualY }))
                onGone: { s.picture = ""; Capture.forget() }
                onTook: w => {
                    // The held picture is already the right moment, unless there is a wait or it is one window by itself.
                    if (Shell.snipVideo || Shell.snipWait || w.window) { s.start(w); return }
                    w.w ? Capture.keep(w.x, w.y, w.w, w.h) : Capture.keep(0, 0, 1, 1)
                    s.picture = ""
                }
            }
        }
    }
    Window {
        id: counter
        visible: s.left > 0 && s.what !== null; color: "transparent"; title: "Countdown"; flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput
        width: 160; height: 160
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop
        LayerShell.Window.margins.top: Math.round((Screen.height - 160) / 2)
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        Rectangle {
            anchors.centerIn: parent; width: 160; height: 160; radius: 80; color: Qt.rgba(.04, .06, .1, .86); border.width: 2; border.color: Shell.snipVideo ? "#ff5566" : "#dfe5ef"
            T { id: num; anchors.centerIn: parent; text: s.left; color: "#ffffff"; font.pixelSize: 72; font.weight: Font.DemiBold; onTextChanged: if (Theme.full) beat.restart() }
            NumberAnimation { id: beat; target: num; property: "scale"; from: 1.25; to: 1; duration: 260; easing.type: Easing.OutCubic }
        }
    }
    // Sits just outside the area, so it is never in the video.
    Window {
        id: ring
        visible: Capture.recording && s.live !== null; color: "transparent"; title: "Recording area"; flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput
        readonly property real pad: 4
        width: Math.round((s.live?.w ?? 0) * Screen.width) + pad * 2; height: Math.round((s.live?.h ?? 0) * Screen.height) + pad * 2
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft
        LayerShell.Window.margins.left: Math.round((s.live?.x ?? 0) * Screen.width) - pad
        LayerShell.Window.margins.top: Math.round((s.live?.y ?? 0) * Screen.height) - pad
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        Rectangle { anchors.fill: parent; color: "transparent"; border.width: 2; border.color: "#ff3448"; radius: 3 }
    }
}
