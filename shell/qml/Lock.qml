import QtQuick
import BMC.System
// After sleep, ten quiet minutes, or Windows key + L.
Item {
    id: l
    property string typed
    property string problem
    property bool byPin: Account.usesPin
    property bool forgot: false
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
    // Asks for whichever was set: a PIN pad or a password box. "Forgot" goes to the account password.
    Rectangle {
        id: panel
        width: 300; height: inner.implicitHeight + 48; radius: 20
        anchors { right: parent.right; rightMargin: l.width * .072; bottom: parent.bottom; bottomMargin: l.height * .115 }
        color: Qt.rgba(.05, .07, .115, .84); border.color: Qt.rgba(1, 1, 1, .16)
        Column {
            id: inner
            x: 24; y: 24; width: parent.width - 48; spacing: 14
            transform: Translate { id: nudge }
            SequentialAnimation { id: shake; loops: 2; NumberAnimation { target: nudge; property: "x"; from: 0; to: 8; duration: 45 } NumberAnimation { target: nudge; property: "x"; to: -8; duration: 70 } NumberAnimation { target: nudge; property: "x"; to: 0; duration: 45 } }
            T { text: l.byPin ? "Enter your PIN" : l.forgot ? "Enter your BMC+ password" : "Enter your password"; font.pixelSize: 17; font.weight: Font.DemiBold; color: "#f6f8fc"; anchors.horizontalCenter: parent.horizontalCenter }
            Row {
                visible: l.byPin; spacing: 15; anchors.horizontalCenter: parent.horizontalCenter
                Accessible.role: Accessible.StaticText; Accessible.name: l.typed.length + " of " + Account.pinLength + " numbers"
                Repeater { model: Account.pinLength; Rectangle { required property int index; width: 11; height: 11; radius: 6; color: index < l.typed.length ? "white" : "transparent"; border.width: 1.5; border.color: "#aab6ca" } }
            }
            Item {
                visible: !l.byPin; width: parent.width; height: 46
                Field { id: pw; label: "Password"; secret: true; anchors.fill: parent; input.anchors.rightMargin: 50; onAccepted: l.open(text) }
                Press {
                    label: "Unlock"; width: 34; height: 34; radius: 8; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    onClicked: l.open(pw.text)
                    Rectangle { anchors.fill: parent; radius: 8; color: "#dfe5ef"; opacity: parent.hovered ? .88 : 1 }
                    Glyph { name: "next"; size: 18; color: "#07101f"; anchors.centerIn: parent }
                }
            }
            T { visible: l.problem; text: l.problem; color: "#ffc2c8"; font.weight: Font.Medium; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; Accessible.role: Accessible.AlertMessage }
            Grid {
                visible: l.byPin; columns: 3; rowSpacing: 10; columnSpacing: 22; anchors.horizontalCenter: parent.horizontalCenter
                Repeater {
                    model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "erase"]
                    Press {
                        id: k
                        required property string modelData
                        width: 56; height: 56; radius: 28; enabled: modelData !== ""; activeFocusOnTab: false
                        label: modelData === "erase" ? "Delete" : modelData
                        onClicked: { modelData === "erase" ? l.typed = l.typed.slice(0, -1) : l.press(modelData); l.forceActiveFocus() }
                        Rectangle { visible: k.modelData !== "" && k.modelData !== "erase"; anchors.fill: parent; radius: 28; color: Qt.rgba(1, 1, 1, k.down ? .32 : k.hovered ? .18 : .09); border.color: Qt.rgba(1, 1, 1, .14) }
                        T { visible: k.modelData !== "erase"; text: k.modelData; font.pixelSize: 21; color: "white"; anchors.centerIn: parent }
                        Glyph { visible: k.modelData === "erase"; name: "erase"; size: 20; color: "#f6f8fc"; anchors.centerIn: parent }
                    }
                }
            }
            Press {
                label: l.byPin ? "Forgot your PIN?" : "Back to PIN"; visible: Account.usesPin
                width: sw.implicitWidth + 12; height: 24; anchors.horizontalCenter: parent.horizontalCenter
                onClicked: { l.byPin = !l.byPin; l.forgot = !l.byPin; l.typed = ""; l.problem = ""; l.byPin ? l.forceActiveFocus() : pw.forceActiveFocus() }
                T { id: sw; text: parent.label; color: "#c4cddd"; anchors.centerIn: parent }
            }
        }
    }
}
