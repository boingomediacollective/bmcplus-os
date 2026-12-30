import QtQuick
import BMC.System
Column {
    id: p
    property var host
    readonly property var resets: ["wall", "plainColor", "wallDim", "wallBlur", "wallColor", "wallFit", "wallTurn", "moving"]
    function add(paths) { if (!paths.length) return; Shell.waiting = true; Store.addWalls(paths) }
    Rectangle {
        width: parent.width; height: width * .4; radius: Theme.r(12); color: Theme.fill; clip: true
        Wall { anchors.fill: parent; anchors.margins: 1; drifts: false }
        Rectangle { visible: drop.containsDrag; anchors.fill: parent; radius: parent.radius; color: Qt.alpha(Theme.on, .5); T { anchors.centerIn: parent; text: "Let go to use it"; color: Theme.pickInk; font.pixelSize: 18; font.weight: Font.DemiBold } }
        Spot { id: drop; quietly: true; act: files => p.add(Files.locals(files).filter(f => Files.kindAt(f) === "picture")) }
        Rectangle {
            anchors { left: parent.left; bottom: parent.bottom; margins: 12 } width: hint.implicitWidth + 24; height: 30; radius: 15; color: "#b010141f"
            T { id: hint; text: "Drop any picture here"; color: "#f1f4f9"; font.pixelSize: 13; anchors.centerIn: parent }
        }
    }
    Card { title: "Pictures"; find: "wallpaper import own custom photo add"; info: "Your pictures are copied to Pictures, Backgrounds, at the size your screen needs. The originals stay as they are."
        Item { width: 1; height: 16 }
        WallTiles { width: parent.width; onWants: p.host.choosePictures(true, p.add) }
        Item { width: 1; height: 16 }
    }
    Card { title: "Adjust"
        OptChips { visible: Shell.wall === "own"; title: "How it fits"; key: "wallFit"; options: [{ id: "fill", name: "Fill" }, { id: "fit", name: "Fit" }, { id: "center", name: "Center" }] }
        OptSlide { title: "Darken"; info: "Helps icons and widgets stand out on a bright picture."; key: "wallDim"; from: 0; to: 80; step: 5 }
        OptSlide { title: "Blur"; key: "wallBlur"; from: 0; to: 40; step: 2; unit: " px" }
        OptSlide { title: "Color strength"; info: "0 is black and white."; key: "wallColor"; from: 0; to: 160; step: 10 }
        OptColor { title: "Plain color"; info: "Shows as the background when picked, and around a picture that doesn’t fill the screen."; value: Pref.plainColor; ready: ["#0a1222", "#05070c", "#14213d", "#1d2b53", "#23262d", "#2d3a4f", "#3b1f2b", "#1f3b34", "#dfe5ef", "#f7fafe"]; onPicked: c => { Pref.plainColor = c } }
        OptSwitch { title: "Moving background"; info: Theme.full ? "A slow drift. It stops on battery and while a window fills the screen." : "Needs the Full look, in Appearance."; can: Theme.full; on: Shell.moving && Theme.full; onFlipped: v => Shell.moving = v }
    }
    Card { title: "Change by itself"; info: Pref.ownWalls.length > 1 ? "Goes through your own " + Pref.ownWalls.length + " pictures." : "Goes through the backgrounds that came with bmcOS. Add two or more of your own to use those instead."
        OptPick { title: "New background"; key: "wallTurn"; find: "slideshow rotate shuffle"; options: [{ id: "off", name: "Never" }, { id: "hour", name: "Every hour" }, { id: "day", name: "Every day" }, { id: "start", name: "Each start" }] }
        Line { title: "Next one now"; Btn { label: "Next"; onClicked: Shell.nextWall() } }
    }
}
