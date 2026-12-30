import QtQuick
import BMC.System
Column {
    id: p
    readonly property bool updates: typeof Laptop !== "undefined" && Laptop.kept
    Component.onCompleted: { Machine.refresh(); Store.look() }
    Image { source: Theme.pic("logo/bmc-plus" + (Theme.light ? "-ink" : "") + ".png"); width: 150; height: width * 1526 / 4887; mipmap: true }
    Card { title: "bmcOS"
        Fact { title: "Version"; value: "bmcOS " + Sys.version }
        Fact { title: "Edition"; value: "Founders" }
        Fact { title: "Running from"; value: !Sys.fromUsb ? "This laptop" : Sys.keeps ? "USB. What you save stays on it." : "USB. Nothing is saved when you turn it off." }
        Fact { visible: !!Machine.now.kernel; title: "Kernel"; value: Machine.now.kernel ?? "" }
        Fact { visible: !!Machine.now.up; title: "On for"; value: { const m = Math.floor((parseInt(Machine.now.up) || 0) / 60), h = Math.floor(m / 60); return h > 48 ? Math.floor(h / 24) + " days" : h > 0 ? h + " h " + m % 60 + " min" : m + " min" } }
    }
    Card { title: "Updates"
        Tell { visible: !p.updates; text: "bmcOS on the USB is updated from your Mac: make the stick again with a newer version." }
        Line { visible: p.updates; title: "bmcOS"; info: "See what’s new, and get it."; Btn { label: "Open Updates"; onClicked: Shell.settingsPage = "updates" } }
        Line { visible: Toolbox.ready; title: "Apps from the Toolbox"; info: Toolbox.jobs.update ? "Updating…" : ""; Btn { label: "Update all"; enabled: !Toolbox.jobs.update; onClicked: Toolbox.update() } }
    }
    Card { title: "This laptop"
        Fact { title: "Laptop"; value: Sys.hardware.laptop ?? "" }
        Fact { title: "Processor"; value: Sys.hardware.processor ?? "" }
        Fact { title: "Graphics"; value: Sys.hardware.graphics ?? "" }
        Fact { title: "Memory"; value: Sys.hardware.memory + " GB" }
        Fact { visible: Store.total > 0; title: "Storage"; value: Store.size(Store.left) + " free of " + Store.size(Store.total) }
        Fact { visible: Screens.list.length > 0; title: "Screen"; value: Screens.list.length ? Screens.list[0].width + " × " + Screens.list[0].height + ", " + Math.round(Screens.list[0].hz) + " Hz" : "" }
        Fact { title: "Name on the network"; value: Machine.now.host ?? "" }
        Line { title: "All of this as text"; info: "For asking for help."; Btn { id: cp; label: "Copy"; onClicked: { all.text = ["bmcOS " + Sys.version, Sys.hardware.laptop, Sys.hardware.processor, Sys.hardware.graphics, Sys.hardware.memory + " GB memory", "Kernel " + Machine.now.kernel].join("\n"); all.selectAll(); all.copy(); label = "Copied" } TextEdit { id: all; visible: false } } }
    }
}
