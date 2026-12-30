import QtQuick
import BMC.System
// A laptop that a founder locked from BMC Hub. It says what the founder wrote, and opens with a founder's BMC+ sign-in.
Item {
    id: l
    property string problem
    property bool ours: false
    focus: true
    function go() { if (Lost.busy) return; problem = ""; Lost.release(email.text, pass.text) }
    Connections {
        target: Lost
        function onReleased(why) { pass.text = ""; l.problem = why; if (why) { Audio.play("error"); pass.forceActiveFocus() } }
    }
    LockFace { anchors.fill: parent }
    Rectangle { anchors.fill: parent; color: "black"; opacity: .45 }
    Column {
        id: say
        x: l.width * .061; width: l.width * .5; anchors.verticalCenter: parent.verticalCenter; spacing: 22
        Image { source: Theme.pic("logo/bmc-plus-white.png"); width: 104; height: width * sourceSize.height / Math.max(1, sourceSize.width); mipmap: true }
        T { text: Lost.erasing ? "Erasing this laptop" : "This laptop is lost"; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: Math.min(64, l.width * .044); font.weight: Font.DemiBold; font.letterSpacing: -2; lineHeight: 1.05; color: "#f6f8fc" }
        T { visible: text && !Lost.erasing; text: Lost.message; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 22; color: "#f6f8fc" }
        T { visible: Lost.erasing; text: "Its files are being removed. It turns off when it’s done."; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 22; color: "#c4cddd" }
    }
    Btn { visible: !l.ours && !Lost.erasing; label: "Unlock as a founder"; big: true; anchors { left: say.left; bottom: parent.bottom; bottomMargin: l.height * .089 } onClicked: { l.ours = true; Net.online ? email.forceActiveFocus() : undefined } }
    Rectangle {
        visible: l.ours && !Lost.erasing
        width: 340; height: inner.implicitHeight + 48; radius: 20
        anchors { right: parent.right; rightMargin: l.width * .061; verticalCenter: parent.verticalCenter }
        color: Qt.rgba(.05, .07, .115, .92); border.color: Qt.rgba(1, 1, 1, .16)
        Column {
            id: inner
            x: 24; y: 24; width: parent.width - 48; spacing: 12
            T { text: Net.online ? "Sign in with BMC+" : "First, get online"; font.pixelSize: 17; font.weight: Font.DemiBold; color: "#f6f8fc" }
            WifiList { visible: !Net.online && Net.available; width: parent.width; most: 5 }
            T { visible: !Net.available && !Net.online; text: "No Wi-Fi adapter found. Plug in a network cable."; color: "#c4cddd"; width: parent.width; wrapMode: Text.WordWrap }
            Field { id: email; visible: Net.online; label: "BMC+ email"; hint: "Email"; width: parent.width; onAccepted: pass.forceActiveFocus() }
            Field { id: pass; visible: Net.online; label: "BMC+ password"; hint: "Password"; secret: true; width: parent.width; onAccepted: l.go() }
            T { visible: l.problem; text: l.problem; color: "#ffc2c8"; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap; Accessible.role: Accessible.AlertMessage }
            Btn { visible: Net.online; width: parent.width; big: true; main: true; enabled: !Lost.busy; label: Lost.busy ? "Checking…" : "Unlock"; onClicked: l.go() }
            T { visible: Net.online; text: "After this it asks for its usual PIN or password."; color: "#c4cddd"; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap }
        }
    }
}
