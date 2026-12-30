import QtQuick
import BMC.System
Column {
    readonly property var resets: ["winButtons", "winFocus", "snap", "snapTop", "winDouble", "winPlace", "altTab", "spaces", "cornerTL", "cornerTR", "cornerBL", "cornerBR"]
    readonly property var acts: [{ id: "none", name: "Nothing" }, { id: "all", name: "Show all windows" }, { id: "desktop", name: "Show the desktop" }, { id: "search", name: "Search" }, { id: "lock", name: "Lock" }]
    Card { title: "Windows"
        OptChips { title: "Window buttons"; info: "Close stays at the edge on both sides."; find: "minimize maximize close left right"; key: "winButtons"; options: [{ id: "right", name: "Right" }, { id: "left", name: "Left" }] }
        OptChips { title: "Double-click a title bar"; key: "winDouble"; options: [{ id: "fill", name: "Fill the screen" }, { id: "minimize", name: "Minimize" }, { id: "nothing", name: "Nothing" }] }
        OptChips { title: "New windows open"; key: "winPlace"; options: [{ id: "center", name: "In the middle" }, { id: "smart", name: "Where there’s room" }, { id: "mouse", name: "At the pointer" }] }
        OptChips { title: "A window comes to the front when you"; key: "winFocus"; find: "focus follows mouse"; options: [{ id: "click", name: "Click it" }, { id: "hover", name: "Point at it" }] }
    }
    Card { title: "Snapping"
        OptSwitch { title: "Snap to the sides"; info: "Drag a window to a side for half the screen, to a corner for a quarter."; find: "tile split"; key: "snap" }
        OptSwitch { title: "Drag to the top fills the screen"; key: "snapTop" }
    }
    Card { title: "Workspaces"
        OptChips { title: "Workspaces"; info: "Each one has its own windows."; find: "virtual desktops spaces"; options: [1, 2, 3, 4, 6].map(n => ({ id: "" + n, name: "" + n })); value: "" + Pref.spaces; onPicked: id => Pref.spaces = parseInt(id) }
        Line { title: "Saved layouts"; info: "Your apps, each in its place, opened with one click."; find: "arrangement window positions"; Btn { label: "Open"; onClicked: Shell.pane = "spaces" } }
        Line { visible: Pref.spaces > 1; title: "Moving between them"; info: "Set the keys you like."; Btn { label: "Open Shortcuts"; onClicked: Shell.openSetting("keys", "Workspaces") } }
    }
    Card { title: "Switching apps"
        OptChips { title: "Alt and Tab shows"; key: "altTab"; options: [{ id: "thumbnail_grid", name: "Pictures" }, { id: "big_icons", name: "Large icons" }, { id: "compact", name: "A short list" }] }
    }
    Card { title: "Hot corners"; info: "Push the pointer into a corner of the screen."
        OptPick { title: "Top left"; key: "cornerTL"; options: acts }
        OptPick { title: "Top right"; key: "cornerTR"; options: acts }
        OptPick { title: "Bottom left"; key: "cornerBL"; options: acts }
        OptPick { title: "Bottom right"; key: "cornerBR"; options: acts }
    }
}
