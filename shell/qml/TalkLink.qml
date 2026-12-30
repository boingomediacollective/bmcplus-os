import QtQuick
import BMC.System
// Joining the two laptops, once: one shows a code, the other types it.
Item {
    id: l
    property string way                // show, type or nothing yet
    property int rest: 0
    readonly property bool waiting: Talk.linking
    function count() { rest = Math.max(0, Math.round((Talk.until - Date.now()) / 1000)) }
    Timer { interval: 1000; repeat: true; triggeredOnStart: true; running: l.way === "show" && Talk.code !== ""; onTriggered: l.count() }
    function back() { Talk.tell("nolink"); way = "" }
    Component.onDestruction: if (way && !Talk.other.name) Talk.tell("nolink")
    Column {
        anchors.centerIn: parent; width: Math.min(560, parent.width - 48); spacing: 10
        Row { spacing: -8; anchors.horizontalCenter: parent.horizontalCenter
            Glyph { name: "laptop"; size: 54 } Glyph { name: "laptop"; size: 54; color: l.waiting ? Theme.on : Theme.quiet } }
        T { text: l.way === "show" ? "Type this on the other laptop" : l.way === "type" ? "Type the code from the other laptop" : "Join your two laptops"; topPadding: 8; font.pixelSize: 24; font.weight: Font.DemiBold; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap }
        T {
            quiet: true; font.pixelSize: 15; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; bottomPadding: 12
            text: l.way === "show" ? "On the other laptop, open BMC Hub, Messages, and choose Type a code. Only give it to your co-founder."
                : l.way === "type" ? "Capitals and dashes don’t matter."
                : "You do this once. After that your messages, files, calls and screens go straight from one laptop to the other, locked so nobody in between can open them."
        }
        Row {
            visible: !l.way; spacing: 10; anchors.horizontalCenter: parent.horizontalCenter
            Btn { label: "Show a code"; main: true; big: true; focus: true; onClicked: { l.way = "show"; Talk.tell("code") } }
            Btn { label: "Type a code"; big: true; onClicked: { l.way = "type"; box.text = ""; box.box.forceActiveFocus() } }
        }
        Rectangle {
            visible: l.way === "show"; width: parent.width; height: 92; radius: 14; color: Theme.fill
            T { anchors.centerIn: parent; text: Talk.code || (Talk.linkProblem ? "" : "Making a code…"); font.pixelSize: Talk.code ? 34 : 16; font.weight: Font.DemiBold; font.letterSpacing: Talk.code ? 2 : 0; Accessible.name: Talk.code.split("").join(" ") }
        }
        T { visible: l.way === "show" && Talk.code !== "" && !Talk.linkProblem; quiet: true; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: l.rest > 0 ? "It works for " + (l.rest > 90 ? Math.ceil(l.rest / 60) + " more minutes." : l.rest + " more seconds.") : "This code ran out." }
        HubWell {
            id: box
            visible: l.way === "type"; width: Math.min(360, parent.width); anchors.horizontalCenter: parent.horizontalCenter; hint: "XXXX-XXXX-XXXX-XXXX"; most: 30
            onAccepted: if (join.enabled) join.clicked()
        }
        T { visible: text; text: Talk.linkProblem; color: Theme.error; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap }
        Row {
            visible: l.way !== ""; spacing: 10; anchors.horizontalCenter: parent.horizontalCenter; topPadding: 8
            Btn { label: "Back"; big: true; onClicked: l.back() }
            Btn { id: join; visible: l.way === "type"; label: l.waiting ? "Joining…" : "Join"; main: true; big: true; enabled: !l.waiting && box.text.replace(/[^0-9a-z]/gi, "").length === 16; onClicked: Talk.tell("link", { code: box.text }) }
            Btn { visible: l.way === "show" && (Talk.linkProblem !== "" || (Talk.code !== "" && l.rest === 0)); label: "New code"; main: true; big: true; onClicked: Talk.tell("code") }
        }
    }
}
