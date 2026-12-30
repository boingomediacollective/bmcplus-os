import QtQuick
import BMC.System
Column {
    id: p
    property var host
    property string say
    Row {
        spacing: 16; bottomPadding: 6
        Rectangle { width: 68; height: 68; radius: 34; color: Theme.fill2; T { text: Account.displayName.slice(0, 1); font.pixelSize: 30; font.weight: Font.DemiBold; anchors.centerIn: parent } }
        Column { anchors.verticalCenter: parent.verticalCenter; spacing: 2; T { text: Account.displayName; font.pixelSize: 20; font.weight: Font.DemiBold } T { text: "Founders Edition"; quiet: true } }
    }
    Card { title: "You"
        Line { title: "BMC+ account"; info: Session.signedIn ? "Signed in as " + Session.email : "Not signed in. BMC Hub and the shared drive need it."; find: "sign in out email supabase"
            Btn { label: Session.signedIn ? "Sign out" : "Sign in"; onClicked: Session.signedIn ? Session.signOut() : Shell.signIn() } }
        Line { id: nm; title: "Name on this laptop"; info: why || "It shows on the lock screen and in the BMC+ menu."; property string why; find: "username"
            Row { spacing: 8
                Field { id: un; label: "Name on this laptop"; width: 190; height: 34; big: 14; text: Account.username; onAccepted: save.clicked() }
                Btn { id: save; label: "Save"; height: 34; enabled: un.text.trim().toLowerCase() !== Account.username; onClicked: { nm.why = Account.takeUsername(un.text); if (!nm.why) Shell.notify("check", "Name changed", Account.displayName) } } } }
        Line { title: "PIN or password"; find: "change pin password"; Btn { label: "Open Lock and PIN"; onClicked: Shell.settingsPage = "lock" } }
        Line { title: "BMC+ password"; info: "Change it at bmcplus.tv. Then sign in here once with the new one."; find: "reset forgot" }
    }
    Card { title: "This setup"; info: "A setup file holds your look, dock, shortcuts and choices. It has no names, passwords, networks or pictures in it."
        Line { title: "Save my setup"; info: "One file with every choice, for your other laptop."; find: "export backup settings"
            Btn { label: "Save a file"; onClicked: { const f = Files.freshPath(Desk.home + "/Documents", "bmcOS setup.json"), why = Pref.exportTo(f); p.say = why || "Saved in Documents as " + f.split("/").pop() + "."; } } }
        Line { title: "Load a setup"; info: "Replaces the choices you have now."; find: "import settings"
            Btn { label: "Choose a file"; onClicked: p.host.chooseFile("Choose a setup file", [".json"], paths => p.say = Pref.importFrom(paths[0]) || "Your setup is loaded.") } }
        Line { title: "Reset everything"; info: "Every choice in Settings goes back to how bmcOS came."; find: "factory default"; Btn { label: "Reset"; onClicked: sure.open = true } }
        Column {
            id: sure
            property bool open: false
            visible: open; width: parent.width; bottomPadding: 14; spacing: 10
            T { text: "Your files, apps, networks, PIN and password stay. Save your setup first if you may want it back."; quiet: true; width: parent.width; wrapMode: Text.WordWrap }
            Row { spacing: 8; Btn { label: "Cancel"; onClicked: sure.open = false } Btn { label: "Reset everything"; main: true; onClicked: { sure.open = false; Pref.resetAll(); p.say = "Everything is back to how bmcOS came." } } }
        }
        Tell { visible: p.say !== ""; text: p.say; color: Theme.ink }
    }
}
