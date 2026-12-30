import QtQuick
import BMC.System
// How a file or folder looks: folders in platinum, pictures as themselves, everything else as a labelled sheet.
Item {
    id: f
    property string kind
    property string path
    property string name
    property int size: 58
    width: size * 1.25; height: size
    readonly property bool picture: kind === "picture" && !path.endsWith(".svg")
    readonly property string app: kind === "app" ? Files.appAt(path) : ""
    AppIcon { visible: f.app !== "" && Shell.app(f.app) !== undefined; app: visible ? f.app : ""; size: f.size * .92; anchors.centerIn: parent }
    AppIcon { visible: f.kind === "folder"; app: "files"; bare: true; folder: f.path; size: f.size; anchors.centerIn: parent }
    Rectangle {
        id: shot
        visible: f.picture && pic.status === Image.Ready
        width: pic.paintedWidth + 4; height: pic.paintedHeight + 4; radius: 4; color: "#dfe5ef"; anchors.centerIn: parent
    }
    Image {
        id: pic
        visible: f.picture; anchors { fill: parent; margins: 3 }
        source: f.picture ? Desk.fileUrl(f.path) : ""; sourceSize: Qt.size(192, 192); asynchronous: true; fillMode: Image.PreserveAspectFit; autoTransform: true
    }
    Rectangle {
        visible: f.kind !== "folder" && !shot.visible && !(f.app && Shell.app(f.app))
        width: f.size * .74; height: f.size * .94; radius: f.size * .09; anchors.centerIn: parent
        gradient: Gradient {
            GradientStop { position: 0; color: f.dark ? "#3a4256" : "#f4f6fa" }
            GradientStop { position: 1; color: f.dark ? "#1d2331" : "#cfd7e4" }
        }
        border.color: Theme.light ? "#97a8c4" : Qt.rgba(1, 1, 1, .2)
        Glyph { visible: f.mark !== ""; name: f.mark || "info"; size: f.size * .34; color: f.dark ? "#dfe5ef" : "#2a3550"; anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: f.size * .16 } }
        T {
            readonly property string tail: f.name.includes(".") ? f.name.split(".").pop() : ""
            text: f.kind !== "app" && tail.length < 5 ? tail.toUpperCase() : ""; font.pixelSize: Math.max(8, f.size * .17); font.weight: Font.Bold
            color: f.dark ? "#dfe5ef" : "#2a3550"; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: f.size * .1 }
        }
    }
    readonly property bool dark: ["video", "zip", "sound"].includes(kind)
    readonly property string mark: ({ video: "play", sound: "music", text: "lines", zip: "zip", picture: "picture", program: "grid", app: "grid" })[kind] ?? ""
}
