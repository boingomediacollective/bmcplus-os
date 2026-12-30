import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["cursorSize", "findPointer"]
    readonly property bool pad: Tune.mice.some(m => m.touchpad)
    readonly property bool mouse: Tune.mice.some(m => !m.touchpad)
    Component.onCompleted: Tune.refreshMice()
    component Flip: OptSwitch { id: f; property bool of_; property string prop; function read() { on = Tune.mouse(of_, prop) ?? false } Component.onCompleted: read(); Connections { target: Tune; function onChanged() { f.read() } } onFlipped: v => { Tune.setMouse(of_, prop, v); on = v } }
    component Speed: OptSlide { id: v; property bool of_; property string prop; from: -100; to: 100; step: 5; say: n => n === 0 ? "Normal" : (n > 0 ? "+" : "") + n; function read() { value = Math.round((Tune.mouse(of_, prop) ?? 0) * 100) } Component.onCompleted: read(); Connections { target: Tune; function onChanged() { v.read() } } onMoved: n => { Tune.setMouse(of_, prop, n / 100); value = n } }
    component Wheel: OptSlide { id: w; property bool of_; from: 25; to: 400; step: 25; function read() { value = Math.round((Tune.mouse(of_, "scrollFactor") ?? 1) * 100) } Component.onCompleted: read(); Connections { target: Tune; function onChanged() { w.read() } } onMoved: n => { Tune.setMouse(of_, "scrollFactor", n / 100); value = n } }
    Card { title: "Touchpad"
        Tell { visible: !p.pad; text: "No touchpad found." }
        Speed { visible: p.pad; title: "Touchpad speed"; of_: true; prop: "pointerAcceleration" }
        Flip { visible: p.pad; title: "Tap to click"; of_: true; prop: "tapToClick" }
        Flip { visible: p.pad; title: "Tap and drag"; info: "Tap, then tap again and hold to move something."; of_: true; prop: "tapAndDrag" }
        Flip { visible: p.pad; title: "Two-finger right-click"; info: "Off uses the lower right corner instead."; of_: true; prop: "clickMethodClickfinger" }
        Flip { visible: p.pad; title: "Reverse touchpad scrolling"; info: "Content follows your fingers, like a phone."; find: "natural"; of_: true; prop: "naturalScroll" }
        Wheel { visible: p.pad; title: "Touchpad scroll speed"; of_: true }
        Flip { visible: p.pad; title: "Ignore the touchpad while typing"; of_: true; prop: "disableWhileTyping" }
        Flip { visible: p.pad && p.mouse; title: "Turn the touchpad off when a mouse is plugged in"; of_: true; prop: "disableEventsOnExternalMouse" }
    }
    Card { visible: p.pad; title: "Three fingers"
        Fact { title: "Swipe up"; value: "Show all windows" } Fact { title: "Swipe down"; value: "Show the desktop" } Fact { title: "Swipe left or right"; value: "Switch apps" }
    }
    Card { title: "Mouse"
        Tell { visible: !p.mouse; text: "Plug in a mouse, or connect one in Bluetooth, to set it up." }
        Speed { visible: p.mouse; title: "Mouse speed"; of_: false; prop: "pointerAcceleration" }
        Flip { visible: p.mouse; title: "Same speed always"; info: "Off speeds the pointer up when you move fast."; find: "acceleration flat gaming"; of_: false; prop: "pointerAccelerationProfileFlat" }
        Flip { visible: p.mouse; title: "Left-handed"; info: "Swaps the two buttons."; of_: false; prop: "leftHanded" }
        Flip { visible: p.mouse; title: "Reverse mouse scrolling"; of_: false; prop: "naturalScroll" }
        Wheel { visible: p.mouse; title: "Mouse scroll speed"; of_: false }
        Flip { visible: p.mouse; title: "Press both buttons for the middle one"; of_: false; prop: "middleEmulation" }
    }
    Card { title: "Pointer"
        OptChips { title: "Pointer size"; find: "cursor bigger"; options: [{ id: "24", name: "Normal" }, { id: "36", name: "Large" }, { id: "48", name: "Larger" }, { id: "72", name: "Huge" }]; value: "" + Pref.cursorSize; onPicked: id => Pref.cursorSize = parseInt(id) }
        OptSwitch { title: "Shake to find the pointer"; info: "Shake the mouse and the pointer grows for a moment."; key: "findPointer" }
    }
}
