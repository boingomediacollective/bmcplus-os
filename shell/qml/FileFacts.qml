import QtQuick
import BMC.System
// "Get info": what a file or folder is, how big, and where.
Glass {
    id: f
    property bool shown: false
    property var paths: []
    property var about: null
    signal wanted(var paths)
    function show(list) { paths = list; about = null; shown = true; wanted(list); forceActiveFocus() }
    visible: shown; tint: Theme.solid; radius: 16; width: 380; height: c.implicitHeight + 44; anchors.centerIn: parent; z: 30
    Keys.onEscapePressed: shown = false
    MouseArea { anchors.fill: parent }
    readonly property string kind: paths.length === 1 ? Files.kindAt(paths[0]) : ""
    readonly property var words: ({ folder: "Folder", picture: "Picture", video: "Video", sound: "Sound", text: "Text", pdf: "PDF", zip: "ZIP or archive", program: "Windows program", other: "File" })
    Column {
        id: c
        x: 22; y: 22; width: parent.width - 44; spacing: 9
        Item {
            width: parent.width; height: 60
            FileFace { visible: f.paths.length === 1; kind: f.kind; path: f.paths[0] ?? ""; name: f.paths[0]?.split("/").pop() ?? ""; size: 54 }
            T { x: f.paths.length === 1 ? 70 : 0; width: parent.width - x; anchors.verticalCenter: parent.verticalCenter; text: f.paths.length === 1 ? f.paths[0].split("/").pop() : f.paths.length + " items"; font.pixelSize: 17; font.weight: Font.DemiBold; elide: Text.ElideMiddle }
        }
        Repeater {
            model: [["Kind", f.paths.length === 1 ? f.words[f.kind] ?? "File" : ""], ["Size", f.about ? f.about.size : "Counting…"], ["Inside", f.about && (f.about.folders || f.about.files > 1) ? f.about.files + " files, " + f.about.folders + " folders" : ""],
                ["Where", f.about ? f.about.where.replace(Desk.home, "Home").split("/").join(" / ") : ""], ["Changed", f.paths.length === 1 ? f.about?.changed ?? "" : ""], ["Made", f.paths.length === 1 ? f.about?.made ?? "" : ""], ["Access", f.about?.locked ? "You can read it, but not change it" : ""]].filter(r => r[1])
            Item {
                required property var modelData
                width: c.width; height: v.implicitHeight
                T { text: parent.modelData[0]; quiet: true }
                T { id: v; x: 90; width: parent.width - 90; text: parent.modelData[1]; wrapMode: Text.WrapAnywhere }
            }
        }
        Btn { label: "Done"; main: true; anchors.right: parent.right; onClicked: f.shown = false }
    }
}
