import QtQuick
import BMC.System
import "hub.js" as Words
import "talk.js" as Say
// A file in a message: pictures as themselves, everything else as a line with what can be done.
Press {
    id: f
    property var about                 // { name, size }
    property var item
    property int n
    property var page
    readonly property string key: item.id + "/" + n
    readonly property var now: Talk.files[key] ?? ({})
    readonly property string kind: Say.fileKind(about.name)
    readonly property bool here: now.state === "here"
    readonly property bool coming: now.state === "coming" && !now.quiet
    readonly property bool shown: kind === "picture" && here && pic.status === Image.Ready
    readonly property string says: coming ? Words.sizeText(now.got ?? 0) + " of " + Words.sizeText(about.size)
        : now.state === "failed" && !now.quiet ? now.why : now.state === "gone" ? (item.mine ? "Moved or deleted on this laptop" : "No longer in Downloads. Get it again.")
        : (item.mine ? "" : here ? "" : Talk.other.on ? "Click to save, " : "Waits for the other laptop, ") + Words.sizeText(about.size)
    height: shown ? pic.height : 48; radius: 10; label: about.name + ", " + says
    onClicked: act()
    function act() {
        if (coming) Talk.tell("nofetch", { id: item.id, n: n })
        else if (here) Shell.openFile(now.path, Files.kindAt(now.path) || kind)
        else if (!item.mine) Talk.tell("fetch", { id: item.id, n: n, keep: true })
    }
    Image {
        id: pic
        visible: f.shown; width: parent.width; height: Math.min(300, implicitWidth ? width * implicitHeight / implicitWidth : 0); fillMode: Image.PreserveAspectCrop
        source: f.kind === "picture" && f.here ? Desk.fileUrl(f.now.path) : ""; asynchronous: true; autoTransform: true; sourceSize.width: 680
    }
    Rectangle { visible: f.shown; width: parent.width; height: pic.height; color: "transparent"; border.color: Theme.ring; radius: 4 }
    Item {
        visible: !f.shown; anchors.fill: parent
        Rectangle { anchors.fill: parent; radius: 10; color: f.hovered ? Theme.fill2 : Theme.fill }
        FileFace { size: 32; x: 6; kind: f.kind === "picture" ? "other" : f.kind; name: f.about.name; anchors.verticalCenter: parent.verticalCenter }
        Column { x: 52; width: parent.width - 92; anchors.verticalCenter: parent.verticalCenter
            T { text: f.about.name; width: parent.width; elide: Text.ElideMiddle; font.weight: Font.Medium }
            T { text: f.says; quiet: f.now.state !== "failed"; color: f.now.state === "failed" ? Theme.error : Theme.quiet; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
        Glyph { name: f.coming ? "close" : f.here ? "next" : f.item.mine ? "" : "down"; size: 16; color: Theme.quiet; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } }
        Rectangle { visible: f.coming; height: 3; radius: 2; color: Theme.on; anchors { left: parent.left; bottom: parent.bottom } width: parent.width * Math.min(1, (f.now.got ?? 0) / Math.max(1, f.about.size)) }
    }
}
