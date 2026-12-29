import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import BMC.System
// The lock screen. The window manager starts it in a program of its own, shows nothing else while it
// runs, and only opens when it ends well. If it stops by accident, the window manager starts it again.
Parts {
    Instantiator {
        model: Qt.application.screens
        Window {
            id: w
            required property var modelData
            required property int index
            screen: modelData; width: modelData.width; height: modelData.height
            visible: true; color: "black"; title: "Locked"
            LayerShell.Window.scope: "lock"
            LayerShell.Window.layer: LayerShell.Window.LayerTop
            LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
            LayerShell.Window.exclusionZone: -1
            LayerShell.Window.keyboardInteractivity: index === 0 ? LayerShell.Window.KeyboardInteractivityExclusive : LayerShell.Window.KeyboardInteractivityNone
            Component.onCompleted: if (index === 0) requestActivate()
            Loader { anchors.fill: parent; focus: true; sourceComponent: w.index === 0 ? face : quiet }
            Component { id: face; Lock { onOpened: { Audio.play("click"); bye.start() } } }
            Component { id: quiet; Image { source: Theme.pic("art/welcome.jpg"); sourceSize.width: 1920; fillMode: Image.PreserveAspectCrop } }
        }
    }
    Timer { id: bye; interval: 60; onTriggered: Desk.leaveLock() }
}
