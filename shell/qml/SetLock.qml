import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["lockAfter", "lockClock", "lockName", "lockLogo", "lockEdition", "lockWall", "noteLocked"]
    Card { title: "Locking"
        OptPick { title: "Lock after"; info: "When nobody touches the laptop. Never during an export, a recording, a live or a video."; options: [1, 2, 5, 10, 15, 30, 60].map(n => ({ id: n, name: n + " min" })).concat([{ id: 0, name: "Never" }]); value: Shell.lockAfter; onPicked: id => Shell.lockAfter = id }
        Line { title: "Lock now"; info: "Windows key and L"; Btn { label: "Lock"; icon: "lock"; onClicked: Shell.lock() } }
    }
    Card { id: ch; title: Account.usesPin ? "Change your PIN" : "Unlock with a PIN"; find: "password code"
        property string say
        property bool fine: false
        property bool asked: false
        Connections { target: Account; function onAnswered(why) { if (!ch.asked) return; ch.asked = false; ch.fine = !why; ch.say = why || "Saved."; if (!why) { oldPin.text = ""; newPin.text = "" } } }
        Column {
            width: parent.width; spacing: 10; topPadding: 16; bottomPadding: 16
            Field { id: oldPin; label: "Current PIN or password"; hint: Account.usesPin ? "Current PIN or password" : "Current password"; secret: true; width: 300 * Math.max(1, Theme.text); height: 42 }
            Field { id: newPin; label: "New PIN"; hint: "New PIN: 4, 6 or 8 numbers"; secret: true; numbers: true; width: 300 * Math.max(1, Theme.text); height: 42; onAccepted: save.clicked() }
            Row { spacing: 8
                Btn { id: save; label: "Save PIN"; main: true; enabled: !Account.busy && oldPin.text !== "" && newPin.text !== ""; onClicked: { ch.asked = true; ch.say = ""; Account.changePin(oldPin.text, newPin.text) } }
                Btn { visible: Account.usesPin && !Account.trial; label: "Use only my password"; enabled: !Account.busy && oldPin.text !== ""; onClicked: { ch.asked = true; ch.say = ""; Account.passwordOnly(oldPin.text) } } }
            T { visible: ch.say !== ""; text: ch.say; color: ch.fine ? Theme.good : Theme.error; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap }
            T { visible: Account.trial; text: "You’re trying bmcOS without a BMC+ sign-in, so there is no password yet."; quiet: true; width: parent.width; wrapMode: Text.WordWrap }
        }
    }
    Card { title: "How the lock screen looks"
        OptChips { title: "Clock"; key: "lockClock"; options: [{ id: "small", name: "Small" }, { id: "thin", name: "Thin" }, { id: "big", name: "Big" }, { id: "none", name: "None" }] }
        OptChips { title: "Background"; key: "lockWall"; options: [{ id: "own", name: "Lock screen’s own" }, { id: "desktop", name: "Same as desktop" }, { id: "black", name: "Black" }] }
        OptChips { title: "BMC+ logo"; key: "lockLogo"; options: [{ id: "white", name: "White" }, { id: "platinum", name: "Platinum" }, { id: "none", name: "None" }] }
        OptSwitch { title: "Your name"; key: "lockName" }
        OptSwitch { title: "“Founders Edition”"; key: "lockEdition" }
        OptSwitch { title: "Tell how many notifications wait"; info: "Only the number, never what they say."; key: "noteLocked" }
    }
}
