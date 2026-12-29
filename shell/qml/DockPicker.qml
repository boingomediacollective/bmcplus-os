import QtQuick
Column {
    id: d
    Line { title: "Position"; first: true; Chips { options: [{ id: "b", name: "Bottom" }, { id: "l", name: "Left" }]; value: Shell.dockLeft ? "l" : "b"; onPicked: id => Shell.dockLeft = id === "l" } }
    Line {
        title: "Size"
        Row { spacing: 14; Slide { width: 170; label: "Dock size"; value: (Shell.dockSize - 70) / 70; step: 5 / 70; onMoved: v => Shell.dockSize = Math.round((70 + v * 70) / 5) * 5 } T { text: Shell.dockSize + "%"; width: 42; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter } }
    }
    Line { title: "Slide away when a window needs the space"; Switch { label: "Slide away when a window needs the space"; on: Shell.dockHides; onFlipped: v => Shell.dockHides = v } }
    T { text: "Apps in the dock"; quiet: true; topPadding: 8; bottomPadding: 6 }
    Grid {
        id: g
        columns: d.width > 520 ? 3 : 2; columnSpacing: 24
        Repeater {
            model: Shell.apps.filter(a => a.id !== "trash")
            Item {
                id: r
                required property var modelData
                width: (d.width - 24 * (g.columns - 1)) / g.columns; height: 42
                Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    T { text: r.modelData.name; font.weight: Font.Medium }
                    T { visible: r.modelData.hint ?? false; text: r.modelData.hint ?? ""; quiet: true; font.pixelSize: 12 }
                }
                Switch { label: r.modelData.name; on: Shell.docked.includes(r.modelData.id); anchors { right: parent.right; verticalCenter: parent.verticalCenter } onFlipped: v => v ? Shell.dockIn(r.modelData.id) : Shell.undock(r.modelData.id) }
            }
        }
    }
}
