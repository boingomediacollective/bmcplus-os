import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["recents"]
    readonly property var apps: Programs.installed.filter(a => a.main && a.flatpak)
    Card { title: "In use right now"
        Repeater { model: Mixer.apps.filter(a => a.records); Fact { required property var modelData; title: modelData.name; value: "Microphone"; tone: Theme.good } }
        Fact { visible: Capture.recording; title: "bmcOS recorder"; value: "Screen"; tone: Theme.good }
        Tell { visible: !Capture.recording && !Mixer.apps.some(a => a.records); text: "No app is using the microphone or recording the screen." }
    }
    Card { title: "What each app may do"; info: "Apps from the Toolbox run in their own box. You decide what gets in."; find: "permission camera microphone internet files"
        Tell { visible: p.apps.length === 0; text: "No apps from the Toolbox yet." }
        Repeater { model: p.apps
            Column { id: a; required property var modelData; readonly property bool open: AppCare.looking === modelData.flatpak; width: parent.width
                Line { title: a.modelData.name; Btn { label: a.open ? "Close" : "Permissions"; onClicked: AppCare.look(a.open ? "" : a.modelData.flatpak) } }
                Column { visible: a.open; x: 18; width: parent.width - 18
                    Repeater { model: a.open ? AppCare.rights : []; OptSwitch { required property var modelData; title: modelData.name; info: modelData.info; on: modelData.on; onFlipped: v => AppCare.allow(a.modelData.flatpak, modelData.id, v) } }
                    Line { title: "Back to what the app came with"; info: "Changes count the next time the app opens."; Btn { label: "Reset"; onClicked: AppCare.resetRights(a.modelData.flatpak) } } } } }
        Tell { visible: Programs.installed.some(a => a.main && !a.flatpak); text: "Apps that aren’t from the Toolbox, such as Brave and Windows programs, can reach your files like you can." }
    }
    Card { title: "On this laptop"
        OptSwitch { title: "Remember recent files"; info: "Search shows them first."; find: "history"; key: "recents" }
        OptSwitch { title: "Remember what you copy"; info: "Windows key and V shows it. It’s forgotten when the laptop turns off, unless you pin it."; find: "clipboard history"; key: "clips" }
        OptSwitch { visible: Pref.clips; title: "Paste what you pick"; info: "Puts it straight into the app in front."; key: "clipPaste" }
        Fact { title: "bmcOS itself"; value: "Has no ads and doesn’t track you" }
    }
}
