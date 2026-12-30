import QtQuick
import BMC.System
Column {
    id: p
    property string say
    function go(key, value, what) { say = Machine.choose(key, "" + value, what) }
    Component.onCompleted: Machine.refresh()
    T { width: parent.width; quiet: true; wrapMode: Text.WordWrap; text: "Each change makes an undo point. If bmcOS doesn’t reach the desktop afterwards, the next start leaves these out by itself." }
    Tell { visible: !(Machine.can.write ?? false); text: "This copy of bmcOS can’t change these. You can only look." }
    Tell { visible: p.say !== ""; text: p.say; color: Theme.error }
    Card { title: "Memory"
        OptSlide { title: "Move idle memory aside"; info: "Higher frees memory for the app in front. Now " + (Machine.now.swap ?? "?") + "."; find: "swappiness swap zram"; from: 0; to: 200; step: 10; unit: ""; value: parseInt(Machine.set.swap ?? Machine.now.swap ?? 60); enabled: Machine.can.write ?? false; onMoved: v => { value = v; hold.restart() } Timer { id: hold; interval: 700; onTriggered: p.go("swap", parent.value, "Idle memory") } }
        OptChips { visible: Machine.can.pages ?? false; title: "Large memory pages"; info: "Always can speed up editing apps, and uses a little more memory."; find: "hugepages"; options: [{ id: "always", name: "Always" }, { id: "madvise", name: "When apps ask" }, { id: "never", name: "Never" }]; value: Machine.set.pages ?? Machine.now.pages ?? ""; onPicked: id => p.go("pages", id, "Large memory pages") }
    }
    Card { title: "Processor and drive"
        OptSlide { visible: Machine.can.floor ?? false; title: "Lowest processor speed"; info: "Higher reacts sooner, and uses more battery."; from: 5; to: 80; step: 5; value: parseInt(Machine.set.floor ?? Machine.now.floor ?? 5); onMoved: v => { value = v; hold2.restart() } Timer { id: hold2; interval: 700; onTriggered: p.go("floor", parent.value, "Lowest processor speed") } }
        Tell { visible: !(Machine.can.floor ?? false); text: "This processor doesn’t let its lowest speed be set." }
        OptPick { visible: (Machine.can.disk ?? []).length > 0; title: "Order of drive work"; info: "Which read or write goes first."; find: "io scheduler"; options: (Machine.can.disk ?? []).map(d => ({ id: d, name: ({ none: "As it comes", "mq-deadline": "Nothing waits long", bfq: "The app in front first", kyber: "Quick reads first" })[d] ?? d })); value: Machine.set.disk ?? Machine.now.disk; onPicked: id => p.go("disk", id, "Order of drive work") }
        Line { title: "Power modes and limits"; Btn { label: "Open Toolbox"; onClicked: Shell.open("toolbox", "power") } }
    }
    Card { title: "Undo"
        Line { title: "Make an undo point now"; info: "Before trying several things."; Btn { label: "Make one"; onClicked: Machine.mark("Made by you") } }
        Repeater { model: Machine.undos.slice(0, 5); Line { id: u; required property var modelData; required property int index; title: modelData.what; info: "Before this change, " + Shell.day(new Date(modelData.at), true) + ", " + Qt.formatTime(new Date(modelData.at), Shell.clock24 ? "HH:mm" : "h:mm AP"); Btn { label: "Go back"; icon: "undo"; onClicked: Machine.undo(u.index) } } }
    }
}
