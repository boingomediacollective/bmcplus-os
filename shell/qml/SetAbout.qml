import QtQuick
import BMC.System
Column {
    id: p
    readonly property bool installed: typeof Laptop !== "undefined" && Laptop.mode === "desk"
    Component.onCompleted: { Machine.refresh(); Store.look() }
    Image { source: Theme.pic("logo/bmc-plus" + (Theme.light ? "-ink" : "") + ".png"); width: 130; height: width * 1526 / 4887; mipmap: true }
    Card { title: "bmcOS"
        Fact { title: "Version"; value: "bmcOS " + Sys.version }
        Fact { title: "Edition"; value: "Founders" }
        Fact { title: "Running from"; value: Sys.fromUsb ? "USB" : "This laptop" }
        Fact { visible: !!Machine.now.kernel; title: "Kernel"; value: Machine.now.kernel ?? "" }
        Fact { visible: !!Machine.now.up; title: "On for"; value: Machine.now.up ?? "" }
    }
    Card { title: "Updates"
        Tell { visible: !p.installed; text: "bmcOS on the USB is updated from your Mac: make the stick again with a newer version." }
        Line { visible: p.installed; title: "This laptop’s bmcOS"; info: "The version before this one is kept, so you can go back."; Btn { label: "Open Installed bmcOS"; onClicked: Shell.settingsPage = "laptop" } }
        Line { visible: Toolbox.ready; title: "Apps from the Toolbox"; info: Toolbox.jobs.update ? "Updating…" : ""; Btn { label: "Update all"; enabled: !Toolbox.jobs.update; onClicked: Toolbox.update() } }
    }
    Card { title: "This laptop"
        Fact { title: "Laptop"; value: Sys.hardware.laptop ?? "" }
        Fact { title: "Processor"; value: Sys.hardware.processor ?? "" }
        Fact { title: "Graphics"; value: Sys.hardware.graphics ?? "" }
        Fact { title: "Memory"; value: Sys.hardware.memory + " GB" }
        Fact { visible: Store.total > 0; title: "Storage"; value: Store.size(Store.left) + " free of " + Store.size(Store.total) }
        Fact { visible: Screens.list.length > 0; title: "Screen"; value: Screens.list.length ? Screens.list[0].w + " × " + Screens.list[0].h + ", " + Math.round(Screens.list[0].hz) + " Hz" : "" }
        Fact { title: "Name on the network"; value: Machine.now.host ?? "" }
        Line { title: "All of this as text"; info: "For asking for help."; Btn { id: cp; label: "Copy"; onClicked: { all.text = ["bmcOS " + Sys.version, Sys.hardware.laptop, Sys.hardware.processor, Sys.hardware.graphics, Sys.hardware.memory + " GB memory", "Kernel " + Machine.now.kernel].join("\n"); all.selectAll(); all.copy(); label = "Copied" } TextEdit { id: all; visible: false } } }
    }
}
