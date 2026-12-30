import QtQuick
import BMC.System
Column {
    readonly property var resets: ["barShape", "barApp", "barSearch", "barPower", "barPercent", "barDate", "barSeconds", "clock24"]
    Card { title: "Shape"
        OptChips { title: "Style"; key: "barShape"; options: [{ id: "joined", name: "Joined to the top" }, { id: "full", name: "Edge to edge" }, { id: "floating", name: "Floating" }] }
    }
    Card { title: "What it shows"
        OptSwitch { title: "Name of the app in front"; key: "barApp" }
        OptSwitch { title: "Search box"; info: "Windows key and S opens search either way."; key: "barSearch" }
        OptSwitch { title: "Power control"; info: "Live processor, graphics and memory, with the power mode."; key: "barPower" }
        OptSwitch { title: "Battery percentage"; key: "barPercent" }
    }
    Card { title: "Clock"
        OptChips { title: "Date"; key: "barDate"; options: [{ id: "none", name: "Time only" }, { id: "day", name: "Day" }, { id: "date", name: "Day and date" }] }
        OptSwitch { title: "Seconds"; key: "barSeconds" }
        OptSwitch { title: "24-hour clock"; on: Shell.clock24; onFlipped: v => Shell.clock24 = v }
    }
}
