pragma Singleton
import QtQuick
import BMC.System

// Colors, sizes and motion for all of bmcOS.
QtObject {
    readonly property bool light: Shell.look === "light"
    readonly property bool full: Shell.effects === "full"

    readonly property color ink: light ? "#0a1c3a" : "#f1f4f9"
    readonly property color quiet: light ? "#3d5070" : "#abb6c8"
    readonly property color fill: light ? Qt.rgba(.06, .22, .47, .07) : Qt.rgba(1, 1, 1, .055)
    readonly property color fill2: light ? Qt.rgba(.06, .22, .47, .13) : Qt.rgba(1, 1, 1, .11)
    readonly property color ring: light ? Qt.rgba(.06, .22, .47, .16) : Qt.rgba(1, 1, 1, .13)
    readonly property color glass: light ? Qt.rgba(1, 1, 1, full ? .62 : .9) : Qt.rgba(.063, .086, .141, full ? .56 : .9)
    readonly property color panel: light ? Qt.rgba(.97, .98, 1, full ? .84 : .97) : Qt.rgba(.059, .075, .114, full ? .82 : .96)
    readonly property color solid: light ? "#f7fafe" : "#10141f"
    readonly property color sheen: light ? Qt.rgba(1, 1, 1, .5) : Qt.rgba(.51, .65, .94, full ? .05 : .09)
    readonly property color inputFill: light ? "#ffffff" : Qt.rgba(.012, .035, .11, .6)
    readonly property color inputLine: light ? "#6b7f9f" : "#8ea3c9"
    readonly property color error: light ? "#b3132b" : "#ffc2c8"
    readonly property color good: light ? "#1c7a4c" : "#7fd9a8"
    readonly property color focus: light ? "#0b57d0" : "#9fcbff"

    // "On" marks what is selected or active; "main" is the big button in each panel.
    readonly property var highlights: ({
        "blue": ["#2168eb", "#ffffff"], "platinum": light ? ["#0a1c3a", "#ffffff"] : ["#dfe5ef", "#07101f"],
        "sky": light ? ["#0b57d0", "#ffffff"] : ["#78adff", "#07101f"], "red": light ? ["#b81f36", "#ffffff"] : ["#ff9aa5", "#07101f"],
        "gold": light ? ["#7d5200", "#ffffff"] : ["#ffd27a", "#07101f"] })
    readonly property var pick: highlights[Shell.highlight] ?? highlights["blue"]
    readonly property color on: pick[0]
    readonly property color pickInk: pick[1]
    readonly property color main: light ? "#0a1c3a" : "#dfe5ef"
    readonly property color mainInk: light ? "#ffffff" : "#07101f"

    readonly property string motion: Shell.motion || (full ? "smooth" : "quick")
    readonly property int quick: ({ off: 0, quick: 120, smooth: 220 })[motion]
    readonly property int slow: ({ off: 0, quick: 160, smooth: 420 })[motion]
    readonly property real pace: ({ off: 0, quick: .5, smooth: 1 })[motion]     // for windows, which KWin moves

    function pic(path) { return Desk.brand + "/" + path }
    function hex(c) { return ("" + c).slice(-6) }
}
