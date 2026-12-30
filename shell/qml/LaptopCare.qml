import QtQuick
import BMC.System
// The installer, from "Install bmcOS on this laptop" on the USB, and the laptop's own recovery screen.
// Every rule about erasing is kept by /usr/lib/bmcplus/disk; these screens only ask it.
Item {
    id: s
    readonly property bool recovery: Laptop.mode === "recovery"
    readonly property bool usb: Laptop.mode === "stick"
    // install: hello, checks, windows, erase, password, last, working, code, updated
    // stick: save, savepass, working, code
    // recovery: home, repair, forgot, erase, password, last, working, code, updated
    property string step: "wait"
    property string problem
    property bool busy: false
    property var info: ({})
    property var found: []           // hardware checks
    property var stick: ({})
    property string ticket
    property string password
    property var job: ({})
    property string doing            // install, update or repair
    readonly property var disk: info.disks && info.disks.length ? info.disks[0] : null
    readonly property var order: recovery ? ["erase", "password", "last"] : ["checks", "windows", "erase", "password", "last"]
    readonly property string gb: disk ? Math.round(disk.size / 1e9) + " GB" : ""

    Component.onCompleted: Laptop.ask("look")
    onStepChanged: { problem = ""; Qt.callLater(() => { const f = { password: pw1, last: word, repair: rpw, update: upw, savepass: s.info.saved === "closed" ? sword : spw1, forgot: fcode, code: proof }[step]; if (f) f.forceActiveFocus() }) }
    function go(name, args) { problem = ""; busy = true; Laptop.ask(name, args ?? {}) }
    function back() { if (usb) { step = "save"; return } const i = order.indexOf(step); step = i > 0 ? order[i - 1] : recovery ? "home" : "hello" }
    function savePassword() {
        if (pw1.text !== pw2.text) { problem = "The two passwords aren’t the same."; Audio.play("error"); return }
        if (pw1.text.length < 8) { problem = "Use at least 8 characters."; Audio.play("error"); return }
        password = pw1.text; step = "last"
    }
    function saveHere() {
        if (spw1.text !== spw2.text) { problem = "The two passwords aren’t the same."; Audio.play("error"); return }
        doing = "save"; go("save_here", { password: spw1.text, word: sword.text })
    }
    function skip() { Shell.stage = Account.ready ? "desk" : "intro" }
    function start() { doing = "install"; go("install", { ticket: ticket, word: word.text, password: password }) }

    Connections {
        target: Laptop
        function onAnswered(name, r) {
            if (name === "look") {
                if (r.lost) { Laptop.ask("look"); return }        // the drive's service is still starting
                s.job = r.job ?? {}
                if (r.problem) { s.problem = r.problem; s.step = "failed"; return }
                if (s.job.running) { s.step = "working"; follow.restart(); return }
                if (s.step === "working") {
                    if (s.job.done) { s.password = ""; Audio.play("finished"); s.step = s.job.code ? "code" : "updated" }
                    else { Audio.play("error"); s.step = "failed"; s.problem = s.job.problem ?? "Something went wrong." }
                    return
                }
                s.info = r
                if (s.step === "wait" && s.usb && !s.job.code && !Shell.saveAsked && (!r.room || r.saved === "other")) {
                    // Nothing to offer on this stick, so say why once and go on.
                    Shell.notify("usb", "This USB can’t save", r.saved === "other" ? "There are other files on it. What you do is gone when you turn the laptop off." : "It needs 16 GB or more. What you do is gone when you turn the laptop off.")
                    s.skip(); return
                }
                if (s.step === "wait") s.step = s.usb && !s.job.code ? "save" : s.job.code ? "code" : s.recovery ? "home" : "hello"
                return
            }
            s.busy = false
            if (r.problem) { s.problem = r.problem; Audio.play("error"); return }
            if (name === "checks") s.found = r.checks
            else if (name === "windows_usb") s.stick = r
            else if (name === "agree") { s.ticket = r.ticket; s.step = "password" }
            else if (name === "install" || name === "update" || name === "repair" || name === "save_here") { spw1.text = spw2.text = sword.text = pw1.text = pw2.text = word.text = rpw.text = upw.text = ""; s.step = "working"; follow.restart() }
            else if (name === "password") { fcode.text = fnew.text = fagain.text = ""; s.step = "changed" }
            else if (name === "back") Sys.restart()
        }
    }
    Timer { id: follow; interval: 500; onTriggered: Laptop.ask("look") }

    Wall { anchors.fill: parent; drifts: false }

    component Card: Glass {
        id: card
        property string name
        property string title
        property string about
        property bool back: false
        default property alias content: body.data
        visible: s.step === name
        tint: Theme.panel; radius: 20
        x: Math.max(24, s.width * .0625); width: 500
        height: Math.min(col.implicitHeight + 64, s.height - 24); y: (s.height - height) / 2
        Column {
            id: col
            x: 36; y: 32; width: parent.width - 72
            Item {
                width: parent.width; height: visible ? 24 : 0; visible: s.order.includes(card.name) || card.back
                Row {
                    visible: s.order.includes(card.name); spacing: 6; Accessible.role: Accessible.StaticText; Accessible.name: "Step " + (s.order.indexOf(card.name) + 1) + " of " + s.order.length
                    Repeater { model: s.order.length; Rectangle { required property int index; width: 26; height: 4; radius: 2; color: index <= s.order.indexOf(card.name) ? "#8cc0ff" : Theme.fill2 } }
                }
                Press { visible: card.back; label: "Back"; width: bt.implicitWidth; height: 22; y: -8; anchors.right: parent.right; onClicked: s.back(); T { id: bt; text: "Back"; font.weight: Font.Medium } }
            }
            T { text: card.title; font.pixelSize: 30; font.weight: Font.DemiBold; font.letterSpacing: -.9; bottomPadding: 6; width: parent.width; wrapMode: Text.WordWrap }
            T { visible: card.about; text: card.about; quiet: true; width: parent.width; wrapMode: Text.WordWrap; bottomPadding: 14 }
            Column { id: body; width: parent.width }
        }
    }
    component Gap: Item { width: 1; height: 16 }
    component Words: T { width: parent.width; wrapMode: Text.WordWrap }
    component Label: T { font.weight: Font.DemiBold; topPadding: 12; bottomPadding: 7 }
    component Problem: Words { text: s.problem || " "; color: Theme.error; font.weight: Font.Medium; topPadding: 10; bottomPadding: 12; Accessible.role: Accessible.AlertMessage }
    component Go: Btn { width: parent.width; big: true; main: true }
    component Row_: Item {
        property string icon
        property string name
        property string text
        property color tone: Theme.ink
        width: parent.width; height: Math.max(44, words.implicitHeight + 20)
        Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
        Glyph { id: g; name: parent.icon; size: 18; color: parent.tone; anchors.verticalCenter: parent.verticalCenter }
        T { x: 32; width: 88; elide: Text.ElideRight; text: parent.name; quiet: true; anchors.verticalCenter: parent.verticalCenter }
        T { id: words; x: 124; width: parent.width - x; text: parent.text; wrapMode: Text.WordWrap; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
    }
    component Choice: Press {
        id: ch
        property string icon
        property string about
        width: parent.width; height: 66; radius: 12
        Rectangle { anchors.fill: parent; radius: 12; color: ch.hovered ? Theme.fill2 : Theme.fill }
        Glyph { x: 18; name: ch.icon; size: 20; color: Theme.ink; anchors.verticalCenter: parent.verticalCenter }
        Column { x: 54; width: parent.width - 70; spacing: 2; anchors.verticalCenter: parent.verticalCenter
            T { text: ch.label; font.pixelSize: 15; font.weight: Font.DemiBold }
            T { text: ch.about; quiet: true; width: parent.width; elide: Text.ElideRight } }
    }

    // ---- the USB: save on it, or start fresh

    Card {
        name: "save"; title: s.info.saved === "closed" ? "Start over on this USB?" : "Save on this USB?"
        about: s.info.saved === "closed" ? "This USB already has saved files. To use them, restart and pick “Run bmcOS from this USB”." : "Your files, apps, settings and sign-in can stay on this USB and come along to any laptop you plug it into."
        Row_ { icon: "lock"; name: "Protected"; text: "Encrypted with a password, so a lost USB gives nothing away" }
        Row_ { icon: "laptop"; name: "Not touched"; text: "This laptop’s own drive, and Windows on it" }
        Gap {}
        Go { label: s.info.saved === "closed" ? "Erase it and start over" : "Save on this USB"; onClicked: s.step = "savepass" }
        Item { width: 1; height: 10 }
        Btn { width: parent.width; big: true; label: Shell.saveAsked ? "Not now" : "Start fresh, without saving"; onClicked: s.skip() }
    }
    Card {
        name: "savepass"; title: "Choose a USB password"; back: true
        about: "You type it each time you start from this USB, before the desktop appears. It can be the same as your BMC+ password. Type it like on a US keyboard."
        Label { visible: s.info.saved === "closed"; text: "Type ERASE to delete what’s saved now" }
        Field { id: sword; visible: s.info.saved === "closed"; label: "Type ERASE to delete what’s saved now"; width: parent.width; onAccepted: spw1.forceActiveFocus() }
        Label { text: "USB password" }
        Field { id: spw1; label: "USB password"; secret: true; width: parent.width; onAccepted: spw2.forceActiveFocus() }
        Label { text: "Type it again" }
        Field { id: spw2; label: "Type it again"; secret: true; width: parent.width; onAccepted: s.saveHere() }
        Problem {}
        Go { enabled: !s.busy; label: s.busy ? "Starting" : "Continue"; onClicked: s.saveHere() }
    }

    // ---- installing

    Card {
        name: "hello"; title: s.disk && s.disk.bmcos ? "bmcOS is already here" : "Put bmcOS on this laptop"
        about: s.disk && s.disk.bmcos ? "This USB has bmcOS " + (s.info.version ?? "") + "." : "bmcOS replaces Windows and becomes the only system on this laptop. Nothing is erased until you say so twice."
        Column {
            visible: !(s.disk && s.disk.bmcos); width: parent.width
            Row_ { icon: "check"; name: "Check"; text: "Test the laptop, and look for your Windows recovery USB" }
            Row_ { icon: "lock"; name: "Protect"; text: "Encrypt the drive with a password only you know" }
            Row_ { icon: "restart"; name: "Go back"; text: "Keep a recovery screen on the laptop, in case an update goes wrong" }
            Gap {}
            Go { label: "Check this laptop"; onClicked: { s.step = "checks"; s.go("checks") } }
        }
        Column {
            visible: !!(s.disk && s.disk.bmcos); width: parent.width; spacing: 10
            Choice { icon: "up"; label: "Update to " + (s.info.version ?? "this version"); about: "Keeps all your files, apps and settings"; onClicked: s.step = "update" }
            Choice { icon: "erase"; label: "Erase and start over"; about: "Deletes everything on this laptop"; onClicked: { s.step = "checks"; s.go("checks") } }
        }
        Item { width: 1; height: 10 }
        Btn { width: parent.width; big: true; label: "Turn off without changing anything"; onClicked: Sys.powerOff() }
    }
    Card {
        name: "checks"; title: s.busy ? "Checking this laptop" : s.found.some(c => c.state === "stop") ? "Not ready yet" : "This laptop is ready"; back: true
        Repeater {
            model: s.found
            Row_ { required property var modelData; name: modelData.name; text: modelData.text; icon: ({ ok: "check", warn: "warn", stop: "close" })[modelData.state]; tone: ({ ok: Theme.good, warn: "#ffd27a", stop: Theme.error })[modelData.state] }
        }
        Problem { visible: s.problem !== "" }
        Gap {}
        Go { visible: s.found.length > 0 && !s.found.some(c => c.state === "stop"); label: "Continue"; onClicked: { s.step = "windows"; s.go("windows_usb") } }
        Item { width: 1; height: 10 }
        Btn { width: parent.width; big: true; enabled: !s.busy; label: "Check again"; onClicked: s.go("checks") }
        // Plugging in the charger shows up by itself.
        Timer { interval: 3000; repeat: true; running: s.step === "checks" && !s.busy && s.found.some(c => c.name === "Power" && c.state === "stop"); onTriggered: Laptop.ask("checks") }
    }
    Card {
        name: "windows"; title: "Your way back to Windows"; back: true
        about: "To put Windows back one day, you need a second USB with Windows on it. Plug it in now, next to this one, and I’ll check it. I only look at it."
        Row_ {
            readonly property string kind: s.stick.kind ?? ""
            icon: kind === "full" ? "check" : kind === "repair" ? "warn" : "usb"; tone: kind === "full" ? Theme.good : kind === "repair" ? "#ffd27a" : Theme.ink
            name: "Second USB"
            text: kind === "full" ? "Found. It can reinstall Windows. Take it out and keep it safe." : kind === "repair" ? "Found, but it can only repair Windows, not reinstall it. Make it again with “Back up system files” ticked." : s.stick.sticks ? "There’s a USB, but no Windows on it" : "Not plugged in"
        }
        Gap {}
        Tick { id: noStick; visible: s.stick.kind !== "full"; width: parent.width; label: "Continue without it. I understand I can’t put Windows back until I make one on another computer." }
        Gap { visible: noStick.visible }
        Go { enabled: s.stick.kind === "full" || noStick.on; label: "Continue"; onClicked: s.step = "erase" }
        Timer { interval: 2500; repeat: true; running: s.step === "windows" && s.stick.kind !== "full"; onTriggered: Laptop.ask("windows_usb") }
    }
    Card {
        name: "erase"; back: true; title: s.disk && s.disk.windows ? "Erase Windows and all files?" : "Erase everything on this laptop?"
        about: s.recovery ? "This deletes every file, app and account on this laptop for good, then sets bmcOS up as new." : "This deletes every file, photo, app and account on this laptop’s own drive for good. It can’t be undone."
        Row_ { icon: "laptop"; name: "Drive"; text: s.disk ? s.gb + (s.disk.name ? ", " + s.disk.name : "") : "None found" }
        Row_ { visible: !s.recovery; icon: "trash"; name: "On it now"; text: !s.disk ? "" : !s.disk.parts.length ? "Nothing" : (s.disk.windows ? "Windows, " : s.disk.bmcos ? "bmcOS, " : "") + s.disk.parts.length + (s.disk.parts.length === 1 ? " section" : " sections") }
        Row_ { visible: !s.recovery; icon: "usb"; name: "Not touched"; text: "This USB and anything else you plug in" }
        Gap {}
        Tick { id: copied; width: parent.width; label: "I’ve copied everything I want to keep" }
        Problem {}
        Go { enabled: copied.on && !!s.disk && !s.busy; label: "Continue"; onClicked: s.go("agree", { disk: s.disk.id, copied: copied.on }) }
        Words { topPadding: 10; quiet: true; horizontalAlignment: Text.AlignHCenter; text: "Nothing is erased yet. I’ll ask once more." }
    }
    Card {
        name: "password"; title: "Choose your laptop password"; back: true
        about: "You type it when the laptop turns on. It locks everything on the drive, so nobody can read it if the laptop is lost. It can be the same as your BMC+ password."
        Label { text: "New password" }
        Field { id: pw1; label: "New password"; secret: true; width: parent.width; onAccepted: pw2.forceActiveFocus() }
        Label { text: "Type it again" }
        Field { id: pw2; label: "Type it again"; secret: true; width: parent.width; onAccepted: s.savePassword() }
        Problem {}
        Go { label: "Continue"; onClicked: s.savePassword() }
    }
    Card {
        name: "last"; title: "Last question"; back: true
        about: "When you press the button, everything on this " + s.gb + " drive is deleted for good" + (s.disk && s.disk.windows ? ", and Windows with it" : "") + "."
        Label { text: "Type ERASE to go ahead" }
        Field { id: word; label: "Type ERASE to go ahead"; width: parent.width; onAccepted: if (text === "ERASE" && !s.busy) s.start() }
        Problem {}
        Btn {   // red, because this is the one that can't be undone
            id: red; width: parent.width; big: true; main: false; enabled: word.text === "ERASE" && !s.busy; label: ""
            Accessible.name: "Erase and install bmcOS"
            onClicked: s.start()
            Rectangle { anchors.fill: parent; radius: 9; color: red.enabled ? "#c9283f" : Theme.fill2 }
            T { anchors.centerIn: parent; text: s.recovery ? "Erase and start over" : "Erase and install bmcOS"; font.pixelSize: 15; font.weight: Font.DemiBold; color: "white" }
        }
        Item { width: 1; height: 10 }
        Btn { width: parent.width; big: true; label: "Stop. Keep everything"; onClicked: s.recovery ? s.step = "home" : Sys.powerOff() }
    }
    Card {
        name: "working"; title: s.usb ? "Getting your USB ready" : s.doing === "update" ? "Updating bmcOS" : s.doing === "repair" ? "Repairing bmcOS" : "Installing bmcOS"
        about: s.usb ? "Leave the USB plugged in. This takes about a minute." : "Keep the charger" + (s.recovery ? "" : " and this USB") + " plugged in. The laptop stays awake by itself."
        Gap {}
        Rectangle {
            width: parent.width; height: 8; radius: 4; color: Theme.fill2
            Accessible.role: Accessible.ProgressBar; Accessible.name: Math.floor(s.job.percent ?? 0) + "%"
            Rectangle { height: 8; radius: 4; color: Theme.main; width: Math.max(8, parent.width * (s.job.percent ?? 0) / 100); Behavior on width { NumberAnimation { duration: 400 } } }
        }
        Item {
            width: parent.width; height: 40
            T { anchors.verticalCenter: parent.verticalCenter; text: s.job.step || "Starting"; font.weight: Font.Medium }
            T { anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: Math.floor(s.job.percent ?? 0) + "%"; quiet: true }
        }
    }
    Card {
        name: "code"; title: "Save your recovery code"
        about: (s.usb ? "This USB now saves what you do. If you forget its password" : "bmcOS is on this laptop. If you ever forget your password") + ", this code is the only other way in. Take a photo of it or write it down, and keep it away from the " + (s.usb ? "USB." : "laptop.")
        CodeCard { width: parent.width; code: s.job.code ?? "" }
        Label { topPadding: 18; text: "Type the last 5 characters, so I know you have it" }
        Field { id: proof; label: "The last 5 characters of the code"; width: parent.width }
        Gap {}
        Go { enabled: proof.text.trim().toUpperCase() === (s.job.code ?? "-----x").slice(-5); label: s.usb ? "Restart to finish" : "Restart into bmcOS"; onClicked: Sys.restart() }
        Words { visible: !s.recovery; topPadding: 10; quiet: true; horizontalAlignment: Text.AlignHCenter; text: s.usb ? "Leave the USB in. Pick “Run bmcOS from this USB” again, then type your new password." : "Take the USB out when the screen goes dark." }
    }
    Card {
        name: "update"; title: "Update to " + (s.info.version ?? "this version"); about: "Your files, apps and settings stay. If the new version doesn’t start, the laptop goes back to the one you have now."; back: true
        Label { text: "Laptop password" }
        Field { id: upw; label: "Laptop password"; secret: true; width: parent.width; onAccepted: ugo.clicked() }
        Problem {}
        Go { id: ugo; enabled: !s.busy && upw.text !== ""; label: s.busy ? "Opening" : "Update"; onClicked: { s.doing = "update"; s.go("update", { disk: s.disk.id, password: upw.text }) } }
    }
    Card {
        name: "updated"; title: s.doing === "repair" ? "bmcOS is repaired" : "bmcOS is updated"; about: "Your files are where you left them." + (s.recovery ? "" : " Take the USB out when the screen goes dark.")
        Go { label: "Restart"; onClicked: Sys.restart() }
    }
    Card {
        name: "failed"; title: "That didn’t work"; about: s.problem
        Words { visible: !!s.job.erased; bottomPadding: 16; text: s.usb ? "What was saved on this USB is erased. The laptop itself wasn’t touched." : s.recovery ? "The drive is partly erased. Start over from here, or from your BMC+ USB." : "The drive is partly erased, so the laptop can’t start on its own yet. This USB still works. Try again." }
        Words { visible: !s.job.erased; bottomPadding: 16; text: "Nothing was erased." }
        Go { label: "Start again"; onClicked: { s.job = {}; s.step = "wait"; Laptop.ask("look") } }
        Item { width: 1; height: 10 }
        Btn { width: parent.width; big: true; label: "Turn off"; onClicked: Sys.powerOff() }
    }

    // ---- recovery

    Card {
        name: "home"; title: "Recovery"; about: s.info.current ? "bmcOS " + s.info.current + " is on this laptop." : "Pick what you need."
        Column {
            width: parent.width; spacing: 8
            Choice { icon: "power"; label: "Start bmcOS"; about: "Restarts the laptop as normal"; onClicked: Sys.restart() }
            Choice { visible: !!s.info.previous; icon: "back"; label: "Use bmcOS " + s.info.previous + " instead"; about: "The other version on this laptop. Your files stay"; onClicked: s.go("back") }
            Choice { icon: "sliders"; label: "Repair bmcOS"; about: "Puts a fresh copy of the system in. Your files stay"; onClicked: s.step = "repair" }
            Choice { icon: "lock"; label: "Forgot your password"; about: "Use your recovery code to pick a new one"; onClicked: s.step = "forgot" }
            Choice { icon: "erase"; label: "Erase this laptop"; about: "Deletes everything and starts over"; onClicked: { copied.on = false; s.step = "erase" } }
        }
        Problem { visible: s.problem !== "" }
        Gap {}
        Btn { width: parent.width; big: true; label: "Turn off"; onClicked: Sys.powerOff() }
    }
    Card {
        name: "repair"; title: "Repair bmcOS"; about: "This puts back the copy of bmcOS kept for recovery" + (s.info.version ? ", version " + s.info.version : "") + ". Your files, apps and settings stay."; back: true
        Label { text: "Laptop password" }
        Field { id: rpw; label: "Laptop password"; secret: true; width: parent.width; onAccepted: rgo.clicked() }
        Problem {}
        Go { id: rgo; enabled: !s.busy && rpw.text !== ""; label: s.busy ? "Opening" : "Repair"; onClicked: { s.doing = "repair"; s.go("repair", { password: rpw.text }) } }
    }
    Card {
        name: "forgot"; title: "Pick a new password"; back: true
        Label { text: "Recovery code" }
        Field { id: fcode; label: "Recovery code"; hint: "XXXXX-XXXXX-XXXXX-XXXXX-XXXXX"; width: parent.width; onAccepted: fnew.forceActiveFocus() }
        Label { text: "New password" }
        Field { id: fnew; label: "New password"; secret: true; width: parent.width; onAccepted: fagain.forceActiveFocus() }
        Label { text: "Type it again" }
        Field { id: fagain; label: "Type it again"; secret: true; width: parent.width; onAccepted: fgo.clicked() }
        Problem {}
        Go { id: fgo; enabled: !s.busy; label: s.busy ? "Changing" : "Change password"; onClicked: { if (fnew.text !== fagain.text) { s.problem = "The two passwords aren’t the same."; Audio.play("error") } else s.go("password", { password: fcode.text, "new": fnew.text }) } }
    }
    Card { name: "changed"; title: "Your password is changed"; about: "Use it the next time the laptop turns on."; Go { label: "Restart"; onClicked: Sys.restart() } }
}
