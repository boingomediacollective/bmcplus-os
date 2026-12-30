import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["deskFiles", "deskTrash", "deskApps", "deskIcon", "widgets", "widgetSize", "widgetLock", "widgetGrid", "weekMonday"]
    function wasReset() { Shell.spots = ({}) }
    Card { title: "Desktop"
        OptSwitch { title: "Show files on the desktop"; info: "They stay in the Desktop folder either way."; key: "deskFiles" }
        OptSwitch { title: "Show the trash"; key: "deskTrash" }
        OptSwitch { title: "Put new apps on the desktop"; info: "Each app you install gets a shortcut."; find: "icon shortcut"; key: "deskApps" }
        OptSlide { title: "Icon size"; key: "deskIcon"; from: 80; to: 150; step: 10 }
    }
    Card { title: "Widgets"
        Repeater { model: [["perf", "Performance"], ["export", "Exports"], ["cal", "Calendar"], ["clock", "Clock"], ["notes", "Notes"]]
            OptSwitch { required property var modelData; title: modelData[1]; on: Shell.widgets.includes(modelData[0]); onFlipped: Shell.widgets = Shell.flip(Shell.widgets, modelData[0]) } }
        OptSlide { title: "Widget size"; key: "widgetSize"; from: 80; to: 140; step: 5 }
        OptSwitch { title: "Lock widgets in place"; info: "Otherwise you can drag them anywhere."; key: "widgetLock" }
        OptChips { title: "Line up to a grid"; key: "widgetGrid"; find: "snap align"; options: [{ id: "0", name: "Off" }, { id: "10", name: "Fine" }, { id: "20", name: "Medium" }, { id: "40", name: "Wide" }] }
        Line { title: "Positions"; info: "Puts every widget back on the right side."; Btn { label: "Put them back"; onClicked: Shell.spots = ({}) } }
    }
}
