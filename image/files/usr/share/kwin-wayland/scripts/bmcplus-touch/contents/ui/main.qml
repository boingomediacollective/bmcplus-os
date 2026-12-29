import QtQuick
import org.kde.kwin
// Three fingers: up shows every window, down shows the desktop, left and right move between apps.
Item {
    function step(back) {
        const all = Workspace.stackingOrder.filter(w => w.normalWindow && !w.skipTaskbar && !w.skipSwitcher)
        if (all.length < 2) return
        // Forward brings up the window that has waited longest; back goes to the one used just before.
        Workspace.activeWindow = back ? all[all.length - 2] : all[0]
    }
    DBusCall { id: all; service: "org.kde.kglobalaccel"; path: "/component/kwin"; dbusInterface: "org.kde.kglobalaccel.Component"; method: "invokeShortcut"; arguments: ["Overview"] }
    SwipeGestureHandler { fingerCount: 3; direction: SwipeGestureHandler.Direction.Up; deviceType: SwipeGestureHandler.Device.Touchpad; onActivated: all.call() }
    SwipeGestureHandler { fingerCount: 3; direction: SwipeGestureHandler.Direction.Down; deviceType: SwipeGestureHandler.Device.Touchpad; onActivated: Workspace.slotToggleShowDesktop() }
    SwipeGestureHandler { fingerCount: 3; direction: SwipeGestureHandler.Direction.Left; deviceType: SwipeGestureHandler.Device.Touchpad; onActivated: step(false) }
    SwipeGestureHandler { fingerCount: 3; direction: SwipeGestureHandler.Direction.Right; deviceType: SwipeGestureHandler.Device.Touchpad; onActivated: step(true) }
}
