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
    // The desktop decides, so nothing happens while it is locked.
    DBusCall { id: all; service: "tv.bmcplus.Shell"; path: "/Shell"; dbusInterface: "tv.bmcplus.Shell"; method: "trigger"; arguments: ["all-windows"] }
    DBusCall { id: clear; service: "tv.bmcplus.Shell"; path: "/Shell"; dbusInterface: "tv.bmcplus.Shell"; method: "trigger"; arguments: ["show-desktop"] }
    SwipeGestureHandler { fingerCount: 3; direction: SwipeGestureHandler.Direction.Up; deviceType: SwipeGestureHandler.Device.Touchpad; onActivated: all.call() }
    SwipeGestureHandler { fingerCount: 3; direction: SwipeGestureHandler.Direction.Down; deviceType: SwipeGestureHandler.Device.Touchpad; onActivated: clear.call() }
    SwipeGestureHandler { fingerCount: 3; direction: SwipeGestureHandler.Direction.Left; deviceType: SwipeGestureHandler.Device.Touchpad; onActivated: step(false) }
    SwipeGestureHandler { fingerCount: 3; direction: SwipeGestureHandler.Direction.Right; deviceType: SwipeGestureHandler.Device.Touchpad; onActivated: step(true) }
}
