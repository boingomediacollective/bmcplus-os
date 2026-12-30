import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import BMC.System
// After a change of size or direction: keep it, or it goes back by itself. That way a picture nobody can see
// never stays. Escape goes back, Enter keeps.
Window {
    id: g
    visible: Screens.trying; color: "transparent"; title: "Keep this display?"; width: 420; height: box.height
    LayerShell.Window.scope: "dock"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityExclusive
    onVisibleChanged: if (visible) back.forceActiveFocus()
    Glass {
        id: box
        width: parent.width; height: c.implicitHeight + 44; radius: 16; tint: Theme.solid
        Keys.onEscapePressed: Screens.undo()
        Column {
            id: c
            x: 22; y: 22; width: parent.width - 44; spacing: 8
            T { text: "Keep this display setting?"; font.pixelSize: 18; font.weight: Font.DemiBold }
            T { text: "It goes back by itself in " + Screens.left + (Screens.left === 1 ? " second." : " seconds."); quiet: true; bottomPadding: 10; Accessible.role: Accessible.AlertMessage }
            Row { spacing: 8; anchors.right: parent.right; Btn { id: back; label: "Go back"; onClicked: Screens.undo() } Btn { label: "Keep it"; main: true; onClicked: Screens.keep() } }
        }
    }
}
