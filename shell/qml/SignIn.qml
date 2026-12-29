import QtQuick
import BMC.System
// The one BMC+ sign-in, used in setup and by every app that needs it.
Column {
    id: s
    property string problem
    property string note
    readonly property alias password: pass.text
    signal done()
    function begin() { (email.text ? pass : email).forceActiveFocus() }
    function clear() { pass.text = "" }
    function go() { if (Session.busy) return; problem = ""; note = ""; Session.signIn(email.text, pass.text) }
    Component.onCompleted: if (Session.email) email.text = Session.email
    component Label: T { font.weight: Font.DemiBold; topPadding: 12; bottomPadding: 7 }
    Connections { target: Net; property bool was: Net.online; function onChanged() { if (Net.online && !was && s.visible) Qt.callLater(s.begin); was = Net.online } }
    Connections {
        target: Session
        enabled: s.visible
        function onEntered(why) { s.problem = why; if (why) { Audio.play("error"); s.begin() } else s.done() }
        function onResetSent(why) { s.problem = why; s.note = why ? "" : "Check your email for a link to set a new password." }
    }
    Column {
        visible: !Net.online; width: parent.width; spacing: 4
        Label { text: "First, get online" }
        WifiList { visible: parent.visible && Net.available; width: parent.width; most: 4 }
        T { visible: !Net.available; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "No Wi-Fi adapter found. Plug in a network cable." }
    }
    Column {
        visible: Net.online; width: parent.width
        Label { text: "BMC+ email" }
        Field { id: email; label: "BMC+ email"; width: parent.width; onAccepted: pass.forceActiveFocus() }
        Label { text: "Password" }
        Field { id: pass; label: "Password"; secret: true; width: parent.width; onAccepted: s.go() }
        T { text: s.problem || s.note || " "; color: s.problem ? Theme.error : Theme.good; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap; topPadding: 10; bottomPadding: 12; Accessible.role: Accessible.AlertMessage }
        Btn { width: parent.width; big: true; main: true; enabled: !Session.busy; label: Session.busy ? "Signing in…" : "Sign in"; onClicked: s.go() }
        Item { width: 1; height: 10 }
        Btn { label: "Forgot password?"; onClicked: { s.problem = ""; s.note = ""; Session.sendReset(email.text) } }
    }
}
