import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["phoneReceive", "phoneFolder", "phoneName"]
    Card { title: "Files"; info: "Phones use the free LocalSend app. It works on Wi-Fi marked as home, and never while this laptop is locked."
        OptSwitch { title: "Phones can send files here"; info: "You’re always asked first."; find: "receive localsend airdrop"; key: "phoneReceive" }
        OptPick { title: "Save them in"; find: "folder downloads"; key: "phoneFolder"; options: ["Downloads", "Desktop", "Pictures", "Videos", "Documents"].map(n => ({ id: n, name: n })) }
        Line { title: "Name phones see"; find: "rename laptop"
            Row { spacing: 8
                Field { id: nm; label: "Name phones see"; text: Pref.phoneName || Account.displayName + "’s laptop"; width: 220; height: 34; big: 14; input.maximumLength: 40; onAccepted: Pref.phoneName = text.trim() }
                Btn { label: "Save"; height: 34; enabled: nm.text.trim() !== "" && nm.text.trim() !== (Pref.phoneName || Account.displayName + "’s laptop"); onClicked: Pref.phoneName = nm.text.trim() } } }
        Line { title: "Send something to a phone"; Btn { label: "Open Phones"; onClicked: Shell.open("phones", "send") } }
    }
    Card { title: "Camera"
        Line { title: "Use a phone as a camera"; info: Phones.camera.on ? (Phones.camera.phone ? "On. A phone is connected." : "On, waiting for a phone.") : "For calls, OBS, Brave and the Camera app."; find: "webcam video call"
            Btn { label: Phones.camera.on ? "See it" : "Set it up"; onClicked: Shell.open("phones", "camera") } }
        Line { visible: Phones.camera.on === true; title: "Turn it off"; Btn { label: "Turn off"; onClicked: Phones.useCamera(false) } }
    }
}
