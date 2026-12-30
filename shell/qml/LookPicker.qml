import QtQuick
import BMC.System
Column {
    id: l
    signal wants()                   // the founder's own pictures, for places that can choose files
    property bool owns: false
    WallTiles { visible: l.owns; width: parent.width; yours: false; onWants: l.wants() }
    Grid {
        visible: !l.owns
        columns: 3; spacing: 10
        Repeater {
            model: Shell.walls
            Press {
                id: w
                required property var modelData
                readonly property bool on: Shell.wall === modelData.id
                width: (l.width - 20) / 3; height: width * .62 + 28; radius: 9; label: modelData.name + " background"
                Accessible.role: Accessible.RadioButton; Accessible.checked: on
                onClicked: Shell.wall = modelData.id
                Rectangle { anchors.fill: parent; radius: 9; color: "transparent"; border.width: 2; border.color: w.on ? Theme.on : "transparent" }
                Image { x: 5; y: 5; width: parent.width - 10; height: parent.height - 32; fillMode: Image.PreserveAspectCrop; source: Theme.pic("walls/" + w.modelData.id + "-small.jpg") }
                T { text: w.modelData.name; font.pixelSize: 13; font.weight: Font.Medium; x: 6; anchors { bottom: parent.bottom; bottomMargin: 6 } }
            }
        }
    }
    T { text: "Theme"; quiet: true; topPadding: 14; bottomPadding: 7 }
    Chips { options: [{ id: "dark", name: "Dark" }, { id: "light", name: "Light" }]; value: Shell.look; onPicked: id => Shell.look = id }
    T { text: "Highlight color"; quiet: true; topPadding: 14; bottomPadding: 7 }
    Chips { options: [{ id: "blue", name: "Platinum and blue" }, { id: "platinum", name: "Platinum" }, { id: "sky", name: "Sky" }, { id: "red", name: "Red" }, { id: "gold", name: "Gold" }]; value: Shell.highlight; onPicked: id => Shell.highlight = id }
    Item { width: 1; height: 12; visible: Theme.full }
    Line { visible: Theme.full; title: "Moving background"; info: "Stops on battery and while a window fills the screen."; Switch { label: "Moving background"; on: Shell.moving; onFlipped: v => Shell.moving = v } }
}
