import QtQuick
import BMC.System
// Making room. Only things that come back by themselves go without a question; the trash asks first.
Column {
    id: c
    property var box
    function bytes(id) { return Store.parts.find(x => x.id === id)?.bytes ?? 0 }
    readonly property real spare: bytes("cache")
    readonly property real trash: bytes("trash")
    property real before: -1
    readonly property bool counted: !Store.busy && Store.total > 0
    readonly property real freed: before >= 0 && counted ? Math.max(0, Store.left - before) : 0
    Component.onCompleted: Store.look()
    function clean() { before = Store.left; Store.clean("cache"); Store.clean("apps") }
    T { text: "Clean up"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; bottomPadding: 14 }
    Rectangle {
        width: parent.width; height: 118; radius: 12; color: Theme.fill
        Column {
            x: 20; spacing: 3; anchors.verticalCenter: parent.verticalCenter
            T { text: Store.total > 0 ? Store.size(Store.left) + " free" : "Looking…"; font.pixelSize: 26; font.weight: Font.DemiBold; font.letterSpacing: -.6 }
            T { quiet: true; text: Store.total > 0 ? "of " + Store.size(Store.total) + (c.freed > 1e6 ? ". You just freed " + Store.size(c.freed) + "." : "") : " " }
            Item { width: 1; height: 9 }
            Rectangle {
                width: c.width - 40; height: 8; radius: 4; color: Theme.fill2
                Rectangle { height: parent.height; radius: 4; color: Theme.on; width: Store.total > 0 ? Math.max(8, parent.width * (1 - Store.left / Store.total)) : 0; Behavior on width { NumberAnimation { duration: Theme.slow; easing.type: Easing.OutCubic } } }
            }
        }
    }
    Item { width: 1; height: 8 }
    Line {
        first: true; title: "Leftovers"; info: (c.counted ? c.spare > 1e6 ? Store.size(c.spare) + " of copies apps keep to open faster" : "Few copies kept by apps" : "Adding up what apps keep") + ", and parts no app uses anymore. Nothing of yours is touched."
        Btn { main: true; label: Store.busy ? "Counting…" : "Clean up"; enabled: !Store.busy; onClicked: c.clean() }
    }
    Line {
        title: "Trash"; info: !c.counted && !c.trash ? "Adding up…" : Files.trashed.length ? Files.trashed.length + (Files.trashed.length === 1 ? " thing, " : " things, ") + Store.size(c.trash) : "It’s empty."
        Row { spacing: 8
            Btn { label: "Open"; onClicked: Shell.open("trash") }
            Btn { label: "Empty"; enabled: Files.trashed.length > 0; onClicked: c.box.asking = { title: "Empty the trash?", body: Files.trashed.length + (Files.trashed.length === 1 ? " thing goes" : " things go") + " away for good.", yes: "Empty it", go: () => { c.before = Store.left; Files.emptyTrash(); Store.look() } } }
        }
    }
    Line { title: "Apps you don’t use"; info: "See how much room each one takes, and remove it."; Btn { label: "Your apps"; onClicked: c.box.go("yours") } }
    T { visible: Store.large.length > 0; text: "Largest files"; topPadding: 22; bottomPadding: 4; font.pixelSize: 16; font.weight: Font.DemiBold; font.letterSpacing: -.1 }
    Repeater {
        model: Store.large.slice(0, 8)
        Line {
            id: f
            required property var modelData
            required property int index
            first: index === 0; title: modelData.name; info: Store.size(modelData.bytes) + ", in " + modelData.path.replace(Desk.home, "Home").split("/").slice(0, -1).join("/")
            Row { spacing: 8
                Btn { label: "Show"; Accessible.name: "Show " + f.title; onClicked: Shell.reveal(f.modelData.path) }
                Btn { label: "Move to Trash"; Accessible.name: label + ", " + f.title; onClicked: { Shell.bin([f.modelData.path]); Store.look() } }
            }
        }
    }
}
