import QtQuick
import BMC.System
// How much bmcOS moves. Settings and the Toolbox both show this.
Column {
    id: m
    property bool first: true
    signal changed()
    Line { first: m.first; title: "Look"; info: Theme.full ? "Live blur and a moving background." : Sys.lightPicked ? "Still glass. Best for this laptop." : "Still glass, so more is left for your apps."; Chips { options: [{ id: "light", name: "Light" }, { id: "full", name: "Full" }]; value: Shell.effects; onPicked: id => { Shell.effects = id; m.changed() } } }
    Line { title: "Animations"; info: ({ off: "Things appear at once.", quick: "Short, so nothing keeps you waiting.", smooth: "Longer and softer." })[Theme.motion]; Chips { options: [{ id: "off", name: "Off" }, { id: "quick", name: "Quick" }, { id: "smooth", name: "Smooth" }]; value: Theme.motion; onPicked: id => { Shell.motion = id; m.changed() } } }
    Line { visible: Theme.full; title: "Moving background"; info: "Stops on battery and while a window fills the screen."; Switch { label: "Moving background"; on: Shell.moving; onFlipped: v => Shell.moving = v } }
}
