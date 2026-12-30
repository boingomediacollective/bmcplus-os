import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["layouts", "capsKey", "keyDelay", "keyRate", "numLock"]
    readonly property var all: Tune.keyboardLayouts()
    function name(id) { return all.find(l => l.id === id)?.name ?? id }
    function put(l) { Pref.layouts = l }
    Card { title: "Layouts"; info: Pref.layouts.length > 1 ? "Windows key, Alt and K goes to the next one." : ""
        Repeater { model: Pref.layouts
            Line { id: l; required property string modelData; required property int index; title: p.name(modelData); info: index === 0 ? "Used first" : ""
                Row { spacing: 8; Btn { visible: l.index > 0; label: "Use first"; onClicked: p.put([l.modelData].concat(Pref.layouts.filter(x => x !== l.modelData))) } Btn { visible: Pref.layouts.length > 1; label: "Remove"; onClicked: p.put(Pref.layouts.filter(x => x !== l.modelData)) } } } }
        OptPick { visible: Pref.layouts.length < 4; title: "Add a layout"; find: "language spanish french german"; hint: "Choose"; options: p.all.filter(l => !Pref.layouts.includes(l.id)); onPicked: id => p.put(Pref.layouts.concat([id])) }
    }
    Card { title: "Typing"
        OptSlide { title: "Wait before repeating"; info: "How long you hold a key before it repeats."; key: "keyDelay"; from: 150; to: 1000; step: 50; unit: " ms" }
        OptSlide { title: "Repeat speed"; key: "keyRate"; from: 2; to: 80; step: 2; unit: " per s" }
        OptSwitch { title: "Num Lock on at start"; key: "numLock" }
        OptPick { title: "Caps Lock key"; key: "capsKey"; find: "control escape"; options: [{ id: "caps", name: "Caps Lock" }, { id: "ctrl", name: "Works as Ctrl" }, { id: "esc", name: "Works as Escape" }, { id: "off", name: "Does nothing" }] }
        Line { title: "Try it here"; Field { label: "Try typing here"; hint: "Type something"; width: 260; height: 36; big: 14 } }
    }
    Card { title: "More"
        Line { title: "Sticky, slow and bounce keys"; Btn { label: "Open Accessibility"; onClicked: Shell.openSetting("access", "Typing help") } }
        Line { title: "Keyboard shortcuts"; Btn { label: "Open Shortcuts"; onClicked: Shell.settingsPage = "keys" } }
    }
}
