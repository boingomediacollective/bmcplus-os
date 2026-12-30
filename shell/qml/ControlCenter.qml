import QtQuick
import BMC.System
// The control center that drops from the top bar.
Glass {
    id: c
    property string page
    tint: Theme.panel
    width: 14 * 2 + 4 * 84 - 10
    height: Math.min(col.implicitHeight + 28, parent.height - 70)
    MouseArea { anchors.fill: parent }
    function show() { page = ""; Net.refresh(false); Audio.refresh(); Blue.refresh(); Links.refresh(); Mixer.refresh() }
    function leave() { if (page) page = ""; else Shell.pane = "" }
    Flickable {
        id: fl
        anchors { fill: parent; margins: 14 } contentHeight: col.implicitHeight; clip: height < contentHeight; interactive: height < contentHeight; boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            width: parent.width; spacing: 12
            ControlGrid { visible: c.page === ""; onMore: p => c.page = p; onMenu: (i, x, y) => menu.show([
                { name: "Edit controls", icon: "sliders", go: () => Shell.editControls() },
                { name: "Take this one out", icon: "minus", go: () => drop(i) },
                { line: true },
                Shell.barControls.includes(cells.get(i).app) ? { name: "Remove from the top bar", icon: "close", go: () => Shell.barControls = Shell.barControls.filter(x => x !== cells.get(i).app) } : { name: "Also show in the top bar", icon: "up", go: () => Shell.barControls = Shell.barControls.concat([cells.get(i).app]) }], { x: x, y: y }) }
            ControlPage { visible: c.page !== ""; width: parent.width; page: c.page; onBack: c.page = "" }
            Item {
                visible: c.page === ""; width: parent.width; height: 32
                Btn { label: "Edit controls"; icon: "sliders"; onClicked: Shell.editControls() }
                T { visible: Sys.hasBattery; quiet: true; text: Sys.battery + "%" + (Sys.charging ? ", plugged in" : ""); anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
            }
        }
    }
    Pop { id: menu; whole: true }
}
