import QtQuick
import BMC.System
import "hub.js" as Words
// One upload: how far it is, and what can be done about it.
Column {
    id: u
    property var up
    property bool plain: false
    readonly property bool going: up.state === "sending" || up.state === "offline"
    spacing: 7
    Item {
        width: parent.width; height: 32
        T { text: u.up.name; width: parent.width - acts.width - 14; elide: Text.ElideMiddle; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
        Row {
            id: acts
            spacing: 6; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            T { visible: u.going; text: Math.floor(100 * u.up.done / Math.max(1, u.up.size)) + "%"; font.weight: Font.Medium; height: 32; verticalAlignment: Text.AlignVCenter; rightPadding: 4 }
            Btn { visible: !u.plain && u.up.state === "failed" && u.up.size > 0; label: "Try again"; onClicked: Hub.retryUpload(u.up.id) }
            Btn { visible: !u.plain && u.up.state !== "done"; label: u.up.state === "failed" ? "Remove" : "Cancel"; onClicked: Hub.cancelUpload(u.up.id) }
        }
    }
    Rectangle { visible: u.going || u.up.state === "waiting"; width: parent.width; height: 5; radius: 3; color: Theme.fill2; Rectangle { width: parent.width * u.up.done / Math.max(1, u.up.size); height: 5; radius: 3; color: u.up.state === "offline" ? Theme.quiet : Theme.main } }
    T {
        width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 13; quiet: u.up.state !== "failed"; color: u.up.state === "failed" ? Theme.error : Theme.quiet
        text: ({ waiting: "Waiting for the one before it", offline: "No connection. It carries on by itself when the Wi-Fi is back.", done: "Uploaded, " + Words.sizeText(u.up.size), failed: u.up.error })[u.up.state] ?? (Words.sizeText(u.up.done) + " of " + Words.sizeText(u.up.size) + (still ? ", " + still : ""))
        readonly property string still: HubData.sending === u.up.id ? Words.timeLeft(HubData.samples, u.up.done, u.up.size) : ""
    }
}
