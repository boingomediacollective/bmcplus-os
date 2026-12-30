import QtQuick
import BMC.System
Column {
    id: p
    property var host
    property string editing
    readonly property var resets: ["dockLeft", "dockSize", "dockHides", "dockGrows", "dockGrow", "dockTips", "dockDots", "dockGap", "dockGlass", "dockAlone", "docked", "appPics"]
    readonly property var shown: Shell.docked.filter(id => id !== "|" && Shell.app(id))
    function move(id, by) { const l = Shell.docked.slice(), i = l.indexOf(id), j = i + by; if (i < 0 || j < 0 || j >= l.length) return; l[i] = l[j]; l[j] = id; Shell.docked = l }
    function wear(id, path) { const m = Object.assign({}, Pref.appPics); if (path) m[id] = path; else delete m[id]; Pref.appPics = m }
    Card { title: "Place and size"
        OptChips { title: "Position"; options: [{ id: "b", name: "Bottom" }, { id: "l", name: "Left" }]; value: Shell.dockLeft ? "l" : "b"; onPicked: id => Shell.dockLeft = id === "l" }
        OptSlide { title: "Size"; from: 70; to: 140; step: 5; value: Shell.dockSize; onMoved: v => Shell.dockSize = v }
        OptSlide { title: "Space between icons"; key: "dockGap"; from: 0; to: 16; unit: " px" }
        OptSwitch { title: "Move away from windows"; info: "It slides out when a window needs the room. Point at the edge to bring it back."; find: "auto hide"; on: Shell.dockHides; onFlipped: v => Shell.dockHides = v }
    }
    Card { title: "Behavior"
        OptSwitch { title: "Icons grow under the pointer"; find: "magnification zoom"; on: Shell.dockGrows; onFlipped: v => Shell.dockGrows = v }
        OptSlide { visible: Shell.dockGrows; title: "How much they grow"; key: "dockGrow"; from: 100; to: 180; step: 5 }
        OptSwitch { title: "Names above icons"; info: "The app you point at says its name."; key: "dockTips" }
        OptSwitch { title: "Dot under open apps"; key: "dockDots" }
        OptSwitch { title: "Glass behind the dock"; info: "Off lets the icons float."; key: "dockGlass" }
        OptSwitch { title: "Only open apps"; info: "Apps you keep in the dock hide until they are open."; key: "dockAlone" }
    }
    Card { id: icons; title: "Icons"; find: "custom change app icon picture order"; info: "Change the picture of any app, or its place. You can also drag icons in the dock itself."
        Repeater {
            model: p.shown
            Column {
                id: row
                required property string modelData
                required property int index
                readonly property var app: Shell.app(modelData)
                readonly property bool open: p.editing === modelData
                width: parent.width
                Item {
                    width: parent.width; height: 58
                    Rectangle { visible: row.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
                    AppIcon { id: face; app: row.modelData; size: 38; anchors.verticalCenter: parent.verticalCenter }
                    T { x: 52; text: row.app.name; font.weight: Font.Medium; width: parent.width - 330; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                    Row {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 6
                        Btn { icon: "back"; label: ""; Accessible.name: "Move " + row.app.name + " earlier"; enabled: row.index > 0; onClicked: p.move(row.modelData, -1) }
                        Btn { icon: "next"; label: ""; Accessible.name: "Move " + row.app.name + " later"; enabled: row.index < p.shown.length - 1; onClicked: p.move(row.modelData, 1) }
                        Btn { label: "Icon"; Accessible.name: "Change the icon of " + row.app.name; onClicked: p.host.choosePictures(false, paths => { const f = Store.addAppPicture(paths[0]); f ? p.wear(row.modelData, f) : Shell.notify("picture", "Icon", "That picture couldn’t be read.") }) }
                        Btn { visible: row.modelData in Pref.appPics; icon: "undo"; label: ""; Accessible.name: "Give " + row.app.name + " its own icon back"; onClicked: p.wear(row.modelData, "") }
                        Btn { icon: "close"; label: ""; Accessible.name: "Take " + row.app.name + " out of the dock"; onClicked: Shell.undock(row.modelData) }
                    }
                }
            }
        }
    }
    Card { title: "Add to the dock"; visible: rest.count > 0
        Repeater { id: rest; model: Shell.apps.filter(a => a.id !== "trash" && !Shell.docked.includes(a.id))
            Line { id: r; required property var modelData; title: modelData.name; info: modelData.hint ?? ""; Btn { label: "Add"; icon: "plus"; onClicked: Shell.dockIn(r.modelData.id) } } }
    }
    Card { title: "Look of the icons"; Line { title: "Style, tiles and corners"; find: "platinum color line"; Btn { label: "Open Appearance"; onClicked: Shell.openSetting("look", "Icons") } } }
}
