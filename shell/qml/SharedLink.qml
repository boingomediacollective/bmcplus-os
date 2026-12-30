import QtQuick
import BMC.System
// Joining this laptop to the shared drive, or saying why it can't be reached.
Item {
    id: s
    property string problem
    readonly property bool joining: Shared.state === "new" || Shared.state === "unlinked"
    readonly property var words: ({
        "new": ["Link the shared drive", "On the home PC, open BMC+ Share and choose Link a laptop. Type the code it shows."],
        unlinked: ["This laptop was unlinked", "To use the shared drive again, get a new code from BMC+ Share on the home PC."],
        off: ["The shared drive is off", "The home PC is off, asleep or not online. This opens by itself when it’s back."],
        unplugged: ["The drive isn’t plugged in", "The home PC is on, but its external drive isn’t connected. This opens by itself once it is."],
        signin: ["Sign in to BMC+", "The shared drive opens once you’re signed in."],
        account: ["That’s a different account", "This laptop’s drive link belongs to another BMC+ account. Sign in with that one, or unlink this laptop."],
        missing: ["The shared drive is starting", "This takes a moment."],
        on: ["", ""] })[Shared.state] ?? ["", ""]
    Connections { target: Shared; function onLinked(why) { s.problem = why; if (why) { Audio.play("error"); code.forceActiveFocus() } else { code.text = ""; Audio.play("plugged") } } }
    onVisibleChanged: if (visible && joining) code.forceActiveFocus()
    Component.onCompleted: if (visible && joining) Qt.callLater(() => code.forceActiveFocus())
    function join() { if (Shared.linking) return; problem = code.text.trim() ? "" : "Type the code first."; if (!problem) Shared.link(code.text) }
    Column {
        anchors.centerIn: parent; width: Math.min(400, parent.width - 48); spacing: 8
        FileFace { kind: "folder"; size: 84; anchors.horizontalCenter: parent.horizontalCenter }
        T { text: s.words[0]; topPadding: 8; font.pixelSize: 22; font.weight: Font.DemiBold; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap }
        T { text: s.words[1]; quiet: true; font.pixelSize: 15; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; bottomPadding: 8 }
        Field {
            id: code
            visible: s.joining; width: parent.width; label: "Link code"; hint: "XXXX-XXXX-XXXX-XXXX"
            input.maximumLength: 24; input.font.capitalization: Font.AllUppercase; input.font.letterSpacing: 1; input.horizontalAlignment: TextInput.AlignLeft
            onAccepted: s.join()
        }
        T { visible: s.joining && s.problem !== ""; text: s.problem; color: Theme.error; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap; Accessible.role: Accessible.AlertMessage }
        Btn { visible: s.joining; width: parent.width; big: true; main: true; enabled: !Shared.linking; label: Shared.linking ? "Linking…" : "Link this laptop"; onClicked: s.join() }
        Row {
            visible: !s.joining && Shared.state !== "missing"; spacing: 8; anchors.horizontalCenter: parent.horizontalCenter
            Btn { visible: Shared.state === "off"; label: "Try now"; icon: "restart"; onClicked: Shared.retry() }
            Btn { visible: Shared.state === "signin" || Shared.state === "account"; main: true; label: "Sign in"; onClicked: Shell.signIn() }
            Btn { visible: Shared.state === "account"; label: "Unlink this laptop"; onClicked: Shared.unlink() }
        }
    }
}
