import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["offAfter", "sleepAfter", "offAfterPlug", "sleepAfterPlug", "powerKey", "awakeBusy", "lowAt", "lowDo"]
    readonly property var times: [1, 2, 3, 5, 10, 15, 20, 30, 45, 60, 120].map(n => ({ id: n, name: n < 60 ? n + " min" : n / 60 + (n > 60 ? " hours" : " hour") })).concat([{ id: 0, name: "Never" }])
    Component.onCompleted: Machine.refresh()
    Card { title: "Power mode"
        Fact { visible: Sys.hasBattery; title: "Battery"; value: Sys.battery + "%" + (Sys.charging ? ", charging" : "") }
        OptChips { title: "Mode"; info: Shell.powerWords[Sys.mode]; find: "performance speed quiet"; options: [{ id: "auto", name: "Automatic" }, { id: "edit", name: "Edit" }, { id: "render", name: "Render" }, { id: "live", name: "Live" }, { id: "quiet", name: "Quiet" }]; value: Sys.mode; onPicked: id => Sys.mode = id }
        OptSwitch { title: "Boost the app in front"; info: "Gives editing apps more of the processor while you use them."; on: Care.boost; onFlipped: v => Care.boost = v }
        OptSwitch { title: "Pause idle apps when memory runs low"; info: Care.paused.length ? "Paused now: " + Care.paused.map(id => Shell.app(id)?.name ?? id).join(", ") : "Exports, recordings and lives are never paused."; on: Care.pauses; onFlipped: v => Care.pauses = v }
        Line { title: "Choose where power goes"; info: "Between your open apps, with speed limits."; Btn { label: "Open Toolbox"; onClicked: Shell.open("toolbox", "power") } }
    }
    Card { title: "On battery"
        OptPick { title: "Turn the screen off after"; key: "offAfter"; options: p.times }
        OptPick { title: "Sleep after"; key: "sleepAfter"; options: p.times }
    }
    Card { title: "Plugged in"
        OptPick { title: "Turn the screen off after, plugged in"; key: "offAfterPlug"; options: p.times }
        OptPick { title: "Sleep after, plugged in"; key: "sleepAfterPlug"; options: p.times }
        OptSwitch { title: "Stay awake while busy"; info: Care.busy.length ? "Busy now: " + Care.busy.map(b => b.name || b.what).join(", ") : "Recording, exports, uploads and lives."; key: "awakeBusy" }
    }
    Card { title: "Lid and power button"
        OptPick { title: "Closing the lid"; find: "close shut"; options: [{ id: "busy", name: "Sleep, unless it’s busy" }, { id: "sleep", name: "Always sleep" }, { id: "stay", name: "Stay on" }]; value: Care.lid; onPicked: id => Care.lid = id }
        OptPick { title: "Power button"; key: "powerKey"; options: [{ id: "menu", name: "Ask me" }, { id: "sleep", name: "Sleep" }, { id: "lock", name: "Lock" }, { id: "off", name: "Turn off" }, { id: "nothing", name: "Nothing" }] }
    }
    Card { visible: Sys.hasBattery; title: "Battery"
        OptSlide { title: "Call it low at"; key: "lowAt"; from: 5; to: 40; unit: "%" }
        OptChips { title: "When it’s low"; key: "lowDo"; options: [{ id: "warn", name: "Tell me" }, { id: "quiet", name: "Tell me and save power" }] }
        OptChips { visible: Machine.can.charge ?? false; title: "Stop charging at"; info: "A battery that is not always full lasts more years."; find: "charge limit health"; options: ["60", "80", "90", "100"].map(n => ({ id: n, name: n + "%" })); value: "" + (Machine.set.charge ?? 100); onPicked: id => Machine.choose("charge", id, "Charge limit") }
        Tell { visible: !(Machine.can.charge ?? false); text: "This laptop’s battery has no charge limit that can be set." }
    }
}
