import QtQuick
import BMC.System
Column {
    id: p
    property string sure
    readonly property var resets: ["startApps", "openers"]
    readonly property var startable: Shell.apps.filter(a => a.id !== "trash" && !Pref.startApps.includes(a.id))
    Component.onCompleted: { AppCare.refresh(); if (Toolbox.ready) Toolbox.refresh() }
    Card { title: "Open with"; info: "The app that opens each kind of file or link."; find: "default apps browser player"
        Repeater { model: AppCare.openers; OptPick { required property var modelData; title: modelData.name; hint: "Not chosen"; info: modelData.choices.length ? "" : "No app for these yet. The Toolbox has some."; options: modelData.choices; value: modelData.now; onPicked: id => AppCare.setOpener(modelData.id, id) } }
    }
    Card { title: "Open when bmcOS starts"; find: "startup autostart login"
        Tell { visible: Pref.startApps.length === 0; text: "Nothing opens by itself." }
        Repeater { model: Pref.startApps; Line { id: st; required property string modelData; title: Shell.app(modelData)?.name ?? modelData; Btn { label: "Remove"; onClicked: Pref.startApps = Pref.startApps.filter(x => x !== st.modelData) } } }
        OptPick { visible: p.startable.length > 0; title: "Add an app"; options: p.startable.map(a => ({ id: a.id, name: a.name })); value: undefined; onPicked: id => Pref.startApps = Pref.startApps.concat([id]) }
    }
    Card { title: "Installed apps"
        Repeater { model: Programs.installed.filter(a => a.main)
            Line { id: a; required property var modelData; title: modelData.name; info: modelData.flatpak && Toolbox.sizes[modelData.flatpak] ? Store.size(Toolbox.sizes[modelData.flatpak]) : ""
                Row { spacing: 8
                    Btn { visible: !!a.modelData.flatpak; label: "Permissions"; onClicked: { AppCare.look(a.modelData.flatpak); Shell.settingsPage = "privacy" } }
                    Btn { visible: !!a.modelData.flatpak; label: p.sure === a.modelData.id ? "Remove it?" : "Remove"; onClicked: { if (p.sure === a.modelData.id) { Toolbox.remove(a.modelData.flatpak); p.sure = "" } else p.sure = a.modelData.id } } } } }
        Line { title: "Get more apps"; Btn { label: "Open Toolbox"; onClicked: Shell.open("toolbox") } }
    }
}
