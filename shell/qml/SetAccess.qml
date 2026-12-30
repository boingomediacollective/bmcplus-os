import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["contrast", "solid", "focusRing", "filter", "filterStrength", "zoomKeys", "zoomStep", "magnifier", "sticky", "stickyLatch", "slowKeys", "slowDelay", "bounceKeys", "bounceDelay", "mouseKeys", "toggleBeep", "mono", "flash", "screenKeys", "reader", "findPointer", "textScale", "cursorSize"]
    function wasReset() { Mixer.setMono(false) }
    Card { title: "Seeing"
        OptSwitch { title: "Read the screen aloud"; info: Tune.hasReader ? "Speaks what is selected, in bmcOS and in apps." : "The screen reader isn’t part of this copy of bmcOS."; find: "screen reader orca blind voice speech"; key: "reader"; can: Tune.hasReader }
        OptSlide { title: "Text size"; key: "textScale"; from: 85; to: 150; step: 5 }
        OptSwitch { title: "Stronger contrast"; info: "Brighter text, solid panels and clear edges."; key: "contrast" }
        OptSwitch { title: "Solid panels"; info: "No see-through glass."; find: "transparency"; key: "solid" }
        OptSwitch { title: "Always show what the keyboard is on"; info: "A thick ring around the selected button."; find: "focus outline"; key: "focusRing" }
        OptChips { title: "Pointer size"; options: [{ id: "24", name: "Normal" }, { id: "36", name: "Large" }, { id: "48", name: "Larger" }, { id: "72", name: "Huge" }]; value: "" + Pref.cursorSize; onPicked: id => Pref.cursorSize = parseInt(id) }
        OptSwitch { title: "Shake to find the pointer"; key: "findPointer" }
        OptChips { title: "Animations"; find: "reduce motion"; options: [{ id: "off", name: "Off" }, { id: "quick", name: "Quick" }, { id: "smooth", name: "Smooth" }]; value: Theme.motion; onPicked: id => Shell.motion = id }
    }
    Card { title: "Zoom"
        OptSwitch { title: "Zoom with the keyboard"; info: "Windows key and plus to zoom in, minus to zoom out."; find: "magnify"; key: "zoomKeys" }
        OptSlide { visible: Pref.zoomKeys; title: "Zoom step"; key: "zoomStep"; from: 105; to: 200; step: 5 }
        OptSwitch { title: "Magnifying glass"; info: "Only the part around the pointer gets larger."; key: "magnifier" }
    }
    Card { title: "Colors"
        OptPick { title: "Color filter"; info: "Changes the colors of the whole screen."; find: "color blind protanopia deuteranopia tritanopia grayscale invert"; key: "filter"; options: [{ id: "off", name: "None" }, { id: "red", name: "Red is hard to see" }, { id: "green", name: "Green is hard to see" }, { id: "blue", name: "Blue is hard to see" }, { id: "gray", name: "Black and white" }, { id: "invert", name: "Inverted" }] }
        OptSlide { visible: ["red", "green", "blue", "gray"].includes(Pref.filter); title: "Filter strength"; key: "filterStrength"; from: 10; to: 100; step: 5 }
    }
    Card { title: "Hearing"
        OptSwitch { title: "Flash the screen for notifications"; key: "flash" }
        OptSwitch { title: "Both sides the same"; info: "Mono sound, for hearing on one side."; find: "mono"; on: Pref.mono; onFlipped: v => { Pref.mono = v; Mixer.setMono(v) } }
    }
    Card { title: "Typing help"
        OptSwitch { title: "Sticky keys"; info: "Press Shift, Ctrl, Alt or the Windows key one after another instead of together."; key: "sticky" }
        OptSwitch { visible: Pref.sticky; title: "Press twice to keep it held"; key: "stickyLatch" }
        OptSwitch { title: "Slow keys"; info: "A key counts only when you hold it for a moment."; key: "slowKeys" }
        OptSlide { visible: Pref.slowKeys; title: "Hold for"; key: "slowDelay"; from: 50; to: 1500; step: 50; unit: " ms" }
        OptSwitch { title: "Bounce keys"; info: "Ignores the same key pressed twice by accident."; key: "bounceKeys" }
        OptSlide { visible: Pref.bounceKeys; title: "Ignore within"; key: "bounceDelay"; from: 50; to: 1500; step: 50; unit: " ms" }
        OptSwitch { title: "Beep for Caps Lock and Num Lock"; key: "toggleBeep" }
        OptSwitch { title: "Keyboard on the screen"; info: Tune.hasScreenKeys ? "Shows when you tap a text field." : "The on-screen keyboard isn’t part of this copy of bmcOS."; find: "on-screen virtual"; key: "screenKeys"; can: Tune.hasScreenKeys }
    }
    Card { title: "Pointing help"
        OptSwitch { title: "Move the pointer with the number keys"; info: "With Num Lock on. 5 clicks."; find: "mouse keys"; key: "mouseKeys" }
        Line { title: "Speed, clicks and scrolling"; Btn { label: "Open Mouse and touchpad"; onClicked: Shell.settingsPage = "touch" } }
    }
}
