import QtQuick
import BMC.System
// After sleep, ten quiet minutes, or Windows key + L.
Item {
    id: l
    property string typed
    property string problem
    property bool byPin: Account.usesPin
    focus: true
    Component.onCompleted: byPin ? forceActiveFocus() : pw.forceActiveFocus()
    function press(n) {
        if (typed.length >= Account.pinLength) return
        problem = ""; typed += n
        if (typed.length === Account.pinLength) check.start()
    }
    function open(secret) {
        const why = Account.unlock(secret, byPin)
        typed = ""; pw.text = ""
        if (!why) { Shell.enter(); return }
        problem = why; Audio.play("error"); shake.restart()
    }
    Timer { id: check; interval: 120; onTriggered: l.open(l.typed) }
    Keys.onPressed: e => {
        if (!byPin) return
        if (e.key >= Qt.Key_0 && e.key <= Qt.Key_9) press(String.fromCharCode(e.key))
        else if (e.key === Qt.Key_Backspace) typed = typed.slice(0, -1)
    }
    // The small picture stretched large is a blur that costs nothing.
    Image { anchors.fill: parent; source: Theme.pic("walls/" + Shell.wall + "-small.jpg"); sourceSize: Qt.size(20, 12); smooth: true; fillMode: Image.PreserveAspectCrop }
    Rectangle { anchors.fill: parent; color: "#02040a"; opacity: .62 }

    Column {
        x: l.width * .072; y: l.height * .11; width: l.width * .45
        T { text: "Welcome back,\n" + Account.displayName; font.pixelSize: Math.min(76, l.width * .052); font.weight: Font.DemiBold; font.letterSpacing: -3; lineHeight: 1.02; color: "#f6f8fc" }
    }
    Column {
        id: left
        x: l.width * .072; anchors { bottom: parent.bottom; bottomMargin: l.height * .115 } spacing: 14
        readonly property string last: Shell.openApps.count ? Shell.openApps.get(Shell.openApps.count - 1).appId : ""
        T { text: "Pick up where you left off"; font.pixelSize: 18; color: "#c4cddd" }
        Rectangle {
            width: l.width * .42; height: 116; radius: 18; color: Qt.rgba(1, 1, 1, .07); border.color: Qt.rgba(1, 1, 1, .14)
            AppIcon { id: li; app: left.last || "hub"; size: 64; x: 24; anchors.verticalCenter: parent.verticalCenter }
            Column {
                anchors { left: li.right; leftMargin: 20; verticalCenter: parent.verticalCenter } spacing: 3
                T { text: left.last ? Shell.app(left.last).name : "Your desktop"; font.pixelSize: 24; font.weight: Font.DemiBold; color: "#f6f8fc" }
                T { text: left.last ? "Open on your desktop" : "Nothing was open"; font.pixelSize: 15; color: "#c4cddd" }
            }
        }
    }
    // Asks for whichever was set in setup or Settings: the PIN or the password.
    Rectangle {
        id: panel
        width: 340; height: inner.implicitHeight + 56; radius: 20
        x: l.width * .927 - width; anchors.verticalCenter: parent.verticalCenter
        color: Qt.rgba(.05, .07, .115, .8); border.color: Qt.rgba(1, 1, 1, .16)
        Column {
            id: inner
            x: 28; y: 28; width: parent.width - 56; spacing: 0
            transform: Translate { id: nudge }
            SequentialAnimation { id: shake; loops: 2; NumberAnimation { target: nudge; property: "x"; from: 0; to: 8; duration: 45 } NumberAnimation { target: nudge; property: "x"; to: -8; duration: 70 } NumberAnimation { target: nudge; property: "x"; to: 0; duration: 45 } }
            T { text: l.byPin ? "Enter your PIN" : "Enter your password"; font.pixelSize: 18; font.weight: Font.DemiBold; color: "#f6f8fc"; bottomPadding: 14 }
            Rectangle {
                visible: l.byPin; width: parent.width; height: 48; radius: 11; color: Qt.rgba(.012, .035, .11, .6); border.width: 2; border.color: "#6ea8ff"
                Accessible.role: Accessible.EditableText; Accessible.name: "PIN, " + l.typed.length + " of " + Account.pinLength + " numbers"
                Row {
                    anchors.centerIn: parent; spacing: 16
                    Repeater { model: Account.pinLength; Rectangle { required property int index; width: 11; height: 11; radius: 6; color: index < l.typed.length ? "white" : "transparent"; border.width: 1.5; border.color: "#aab6ca" } }
                }
            }
            Field { id: pw; visible: !l.byPin; label: "Password"; secret: true; width: parent.width; onVisibleChanged: if (visible) forceActiveFocus(); onAccepted: l.open(text) }
            T { text: l.problem || " "; color: "#ffc2c8"; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap; topPadding: 10; bottomPadding: 10; Accessible.role: Accessible.AlertMessage }
            Btn { visible: !l.byPin; label: "Unlock"; big: true; main: true; width: parent.width; onClicked: l.open(pw.text) }
            Press {
                label: l.byPin ? "Use password instead" : "Use PIN instead"; visible: Account.usesPin
                width: sw.implicitWidth; height: 30
                onClicked: { l.byPin = !l.byPin; l.typed = ""; l.problem = ""; if (l.byPin) l.forceActiveFocus() }
                T { id: sw; text: parent.label; color: "#c4cddd"; anchors.verticalCenter: parent.verticalCenter }
            }
        }
    }
}
