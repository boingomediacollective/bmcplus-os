import QtQuick
import QtQuick.Effects
import QtQuick.Window
import BMC.System
// Our own apps: platinum on a black tile, or the style picked in Settings. Everyone else's: their own icon.
// A picture chosen for one app wins over all of that.
Item {
    id: a
    property string app
    property int size: 50
    property bool bare: false
    property string folder                              // the folder this stands for, which may have a color of its own
    property string pic: Shell.app(app)?.icon ?? ""     // an added app's own icon
    readonly property string mine: bare ? "" : Pref.appPics[app] ?? ""
    readonly property bool ours: app in marks
    readonly property var marks: ({ hub: "plus", files: "files", toolbox: "sliders", settings: "gear", shared: "people", trash: "trash", text: "lines", photos: "picture", player: "play", calc: "calc", terminal: "code", recorder: "record", fonts: "font", disks: "drive", tasks: "pulse", mail: "mail", calendar: "calendar", notes: "edit", clock: "clock", camera: "camera", phones: "phone", voice: "mic", pdf: "lines", help: "help" })
    readonly property var tones: ({ hub: "#2168eb", files: "#1f7ae0", toolbox: "#5b6b86", settings: "#667387", shared: "#1c8f7a", trash: "#6d7788", text: "#c98a16", photos: "#c0447a", player: "#d1344b", calc: "#e0702a", terminal: "#14181f", recorder: "#c4283d", fonts: "#7a55c7", disks: "#4d6a8c", tasks: "#2f8f5b", mail: "#2b6fd6", calendar: "#c9473a", notes: "#c79a1e", clock: "#2a2f3a", camera: "#5b6675", phones: "#2a7de0", voice: "#b83a62", pdf: "#c8342f", help: "#2f7fae" })
    readonly property string style: bare ? "platinum" : Pref.iconStyle
    readonly property bool tile: ours && !bare && !mine && (style === "color" || Pref.iconTile !== "none")
    readonly property color under: style === "color" ? tones[app] ?? "#2168eb" : ({ dark: "#08090d", light: "#eef2f8", accent: "" + Theme.on })[Pref.iconTile] ?? "#08090d"
    readonly property bool paper: tile && style !== "color" && Pref.iconTile === "light"
    readonly property var folders: ({ blue: "#3f82f5", gold: "#e2b04a", red: "#e4576a", green: "#3fae7c", violet: "#9270e8" })
    readonly property string dye: bare && app === "files" ? folders[Pref.folderPics[folder] ?? Pref.folderColor] ?? "" : !bare && ours && !mine && style === "blue" ? "#4c8dff" : ""
    width: size; height: size
    Rectangle {
        visible: a.tile
        anchors.fill: parent; radius: Math.min(width / 2, a.size * .235 * Pref.iconRound / 100)
        border.width: 1; border.color: a.paper ? Qt.rgba(.1, .2, .4, .2) : Qt.rgba(.89, .91, .96, .3)
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.lighter(a.under, a.style !== "color" && Pref.iconTile === "dark" ? 3.4 : a.paper ? 1.05 : 1.25) }
            GradientStop { position: .62; color: a.under }
        }
    }
    Image {
        id: art
        readonly property bool drawn: a.ours && !a.mine && ["line", "color"].includes(a.style)
        visible: !drawn && !a.dye
        anchors.centerIn: parent
        width: a.tile ? a.size * .86 : a.size; height: width
        sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(width * Screen.devicePixelRatio))
        source: a.mine ? Desk.fileUrl(a.mine) : a.pic ? a.pic : a.app && !drawn ? Theme.pic("icons/" + a.app + ".png") : ""
        smooth: true
    }
    MultiEffect { visible: a.dye !== ""; anchors.fill: art; source: art; colorization: .82; colorizationColor: a.dye || "white"; brightness: .06 }
    Glyph { visible: art.drawn; name: a.ours ? a.marks[a.app] : ""; size: Math.round(a.size * .54); color: a.style === "color" ? "#ffffff" : a.paper ? "#0a1c3a" : a.tile && Pref.iconTile === "accent" ? Theme.pickInk : a.tile ? "#e6ebf4" : Theme.ink; anchors.centerIn: parent }
}
