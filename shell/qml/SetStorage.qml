import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["trashDays", "spaceWarn", "usb"]
    readonly property var tones: ["#2168eb", "#6ea8ff", "#c9d1de", "#8d97a8", "#5fd0a5", "#e0b96a", "#c98adf", "#e58a7a"]
    readonly property real trash: Store.parts.find(x => x.id === "trash")?.bytes ?? 0
    readonly property var show: { const l = Store.parts.filter(x => x.bytes > 0), rest = Store.total - Store.left - l.reduce((a, x) => a + x.bytes, 0); return rest > 0 && !Store.busy ? l.concat([{ name: "bmcOS and the rest", bytes: rest, rest: true }]) : l }
    Component.onCompleted: Store.look()
    Rectangle {
        width: parent.width; height: bar.y + 34 + legend.implicitHeight + 24; radius: Theme.r(12); color: Theme.fill
        T { x: 18; y: 16; font.pixelSize: 17; font.weight: Font.DemiBold; text: Store.total > 0 ? Store.size(Store.left) + " free of " + Store.size(Store.total) : "Looking…" }
        Rectangle { id: bar; x: 18; y: 50; width: parent.width - 36; height: 18; radius: 9; color: Theme.fill2; clip: true
            Row { Repeater { model: p.show; Rectangle { required property var modelData; required property int index; height: 18; width: Math.max(2, bar.width * modelData.bytes / Math.max(1, Store.total)); color: modelData.rest ? Theme.quiet : p.tones[index % 8] } } } }
        Flow { id: legend; x: 18; y: bar.y + 32; width: parent.width - 36; spacing: 16
            Repeater { model: p.show; Row { id: leg; required property var modelData; required property int index; spacing: 7; Rectangle { width: 10; height: 10; radius: 5; color: leg.modelData.rest ? Theme.quiet : p.tones[leg.index % 8]; anchors.verticalCenter: parent.verticalCenter } T { text: leg.modelData.name + " " + Store.size(leg.modelData.bytes); font.pixelSize: 13; quiet: true } } }
            T { visible: Store.busy; text: "Adding up…"; quiet: true; font.pixelSize: 13 } }
    }
    Card { title: "Make room"
        Line { title: "Empty the trash"; info: p.trash > 0 ? Store.size(p.trash) + " in it" : "It’s empty."; Btn { label: "Open trash"; onClicked: Shell.open("trash") } }
        Line { title: "Leftover app files"; info: "Copies apps keep to open faster. They make new ones when needed."; find: "cache clean temporary"; Btn { label: "Clean up"; enabled: !Store.busy; onClicked: Store.clean("cache") } }
        Line { title: "Parts no app uses"; info: "Left behind by apps you removed or updated."; find: "flatpak unused runtime"; Btn { label: "Clean up"; enabled: !Store.busy; onClicked: Store.clean("apps") } }
        OptPick { title: "Empty old things from the trash"; info: "Only things that have been in there this long."; key: "trashDays"; options: [{ id: 0, name: "Never" }, { id: 7, name: "After 7 days" }, { id: 14, name: "After 14 days" }, { id: 30, name: "After 30 days" }, { id: 60, name: "After 60 days" }, { id: 90, name: "After 90 days" }] }
        OptSwitch { title: "Tell me when space runs low"; key: "spaceWarn" }
    }
    Card { visible: Store.large.length > 0; title: "Largest files"
        Repeater { model: Store.large.slice(0, 10); Line { id: f; required property var modelData; title: modelData.name; info: Store.size(modelData.bytes) + ", in " + modelData.path.replace(Desk.home, "Home").split("/").slice(0, -1).join("/"); Btn { label: "Show"; onClicked: Shell.openFile(f.modelData.path.split("/").slice(0, -1).join("/")) } } }
    }
    Card { title: "Drives"
        OptSwitch { title: "Offer to copy camera cards"; info: "Photos and videos go into a folder for each day."; find: "import sd dcim photos"; key: "cameraCards" }
        OptChips { title: "When you plug in a USB drive"; key: "usb"; options: [{ id: "ask", name: "Ask me" }, { id: "open", name: "Open it" }, { id: "nothing", name: "Nothing" }] }
        Line { visible: Shell.app("disks") !== undefined; title: "Erase or format a drive"; Btn { label: "Open Disks"; onClicked: Shell.open("disks") } }
        Line { title: "Remove apps"; Btn { label: "Open Apps"; onClicked: Shell.settingsPage = "apps" } }
    }
}
