import QtQuick
import BMC.System
Column {
    id: p
    property string taking
    property string say
    readonly property var parts: ["bmcOS", "Capture", "Windows", "Workspaces", "Accessibility"]
    readonly property var words: ({ Meta: "Windows key", Ctrl: "Ctrl", Alt: "Alt", Shift: "Shift", Print: "Print Screen", PgUp: "Page Up", PgDown: "Page Down", Return: "Enter", Left: "←", Right: "→", Up: "↑", Down: "↓" })
    function plain(k) { return k.split(" | ").filter(x => x).map(one => one.replace(/\+\+$/, "+Plus").split("+").map(w => words[w] ?? w).join(" + ")) }
    Component.onCompleted: Tune.readShortcuts()
    T { width: parent.width; quiet: true; wrapMode: Text.WordWrap; text: "Click a shortcut and press the keys you want. Backspace leaves it without keys, Escape changes nothing." }
    T { visible: p.say !== ""; topPadding: 10; width: parent.width; wrapMode: Text.WordWrap; text: p.say; color: Theme.error; font.weight: Font.Medium; Accessible.role: Accessible.AlertMessage }
    Tell { visible: Tune.shortcuts.length === 0; text: "Shortcuts aren’t answering right now." }
    Repeater {
        model: Tune.shortcuts.length ? p.parts : []
        Card { id: c; required property string modelData; title: modelData
            Repeater { model: Tune.shortcuts.filter(s => s.group === c.modelData)
                Line { id: l; required property var modelData; title: modelData.name
                    readonly property bool on: p.taking === modelData.id
                    Row { spacing: 8
                        Btn { visible: l.modelData.keys !== l.modelData.normal && !l.on; icon: "undo"; label: ""; Accessible.name: "Put " + l.title + " back to " + p.plain(l.modelData.normal).join(" or "); onClicked: p.say = Tune.setShortcut(l.modelData.id, l.modelData.normal) }
                        Press {
                            id: k
                            width: Math.max(120, keys.implicitWidth + 24); height: 32; solid: true; label: l.title + ": " + (p.plain(l.modelData.keys).join(" or ") || "no keys")
                            onClicked: { p.say = ""; p.taking = l.modelData.id; Desk.guard(true); forceActiveFocus() }
                            onActiveFocusChanged: if (!activeFocus && l.on) stop()
                            Component.onDestruction: if (l.on) Desk.guard(false)
                            function stop() { p.taking = ""; Desk.guard(false) }
                            Keys.priority: Keys.BeforeItem
                            Keys.onPressed: e => {
                                if (!l.on) return
                                e.accepted = true
                                if (e.key === Qt.Key_Escape && !e.modifiers) { stop(); return }
                                if (e.key === Qt.Key_Backspace && !e.modifiers) { stop(); p.say = Tune.setShortcut(l.modelData.id, ""); return }
                                const keys = Tune.keysFrom(e.key, e.modifiers)
                                if (!keys) { if (![Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta, Qt.Key_AltGr, Qt.Key_Super_L, Qt.Key_Super_R].includes(e.key)) p.say = "Hold the Windows key, Ctrl or Alt as well."; return }
                                stop(); p.say = Tune.setShortcut(l.modelData.id, keys)
                            }
                            Rectangle { anchors.fill: parent; radius: 7; color: l.on ? Theme.on : k.hovered ? Theme.fill2 : Theme.fill; border.width: 1; border.color: Theme.ring }
                            T { id: keys; anchors.centerIn: parent; font.pixelSize: 13; font.weight: Font.Medium; color: l.on ? Theme.pickInk : Theme.ink; text: l.on ? "Press the keys" : p.plain(l.modelData.keys)[0] ?? "None" }
                        } } } }
        }
    }
    Card { visible: Tune.shortcuts.length > 0; title: "All shortcuts"; Line { title: "Back to how they came"; Btn { label: "Reset shortcuts"; onClicked: { Tune.resetShortcuts(); p.say = "" } } } }
}
