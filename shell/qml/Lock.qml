import QtQuick
import BMC.System
// After sleep, ten quiet minutes, or Windows key + L.
Item {
    id: l
    property string typed
    property string problem
    property bool byPin: Account.usesPin
    property bool forgot: false
    signal opened()
    focus: true
    Component.onCompleted: byPin ? forceActiveFocus() : pw.forceActiveFocus()
    function press(n) {
        if (typed.length >= Account.pinLength || Account.busy) return
        problem = ""; typed += n
        if (typed.length === Account.pinLength) check.start()
    }
    function open(secret) { if (!Account.busy) Account.unlock(secret, byPin) }
    Connections {
        target: Account
        function onAnswered(why) {
            l.typed = ""; pw.text = ""
            if (!why) { l.opened(); return }
            l.problem = why; Audio.play("error"); shake.restart()
        }
    }
    Timer { id: check; interval: 120; onTriggered: l.open(l.typed) }
    Keys.onPressed: e => {
        if (!byPin) return
        if (e.key >= Qt.Key_0 && e.key <= Qt.Key_9) press(String.fromCharCode(e.key))
        else if (e.key === Qt.Key_Backspace) typed = typed.slice(0, -1)
    }
    LockFace { anchors.fill: parent }
    T { visible: Pref.lockEdition; x: l.width * .061; y: l.height * .08; text: "Founders Edition"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.4; color: "#f6f8fc" }
    Image { visible: Pref.lockLogo !== "none"; source: Theme.pic(Pref.lockLogo === "platinum" ? "logo/bmc-plus.png" : "logo/bmc-plus-white.png"); width: 104; height: width * sourceSize.height / Math.max(1, sourceSize.width); mipmap: true; anchors { left: hi.left; bottom: hi.top; bottomMargin: 36 } }
    T {
        id: hi
        x: l.width * .061; width: l.width * .5; anchors.verticalCenter: parent.verticalCenter
        text: Pref.lockName ? "Welcome back,\n" + Account.displayName : "Welcome back"; elide: Text.ElideRight
        font.pixelSize: Math.min(76, l.width * .053); font.weight: Font.DemiBold; font.letterSpacing: -3; lineHeightMode: Text.FixedHeight; lineHeight: font.pixelSize * 1.05; color: "#f6f8fc"
    }

    Column {
        x: l.width * .061; anchors { bottom: parent.bottom; bottomMargin: l.height * .089 }
        id: foot
        property date now: new Date()
        property int waiting: 0
        readonly property int tall: ({ thin: 76, big: 104 })[Pref.lockClock] ?? 44
        Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: { foot.now = new Date(); if (Pref.noteLocked) foot.waiting = Desk.load("waiting", 0) } }
        T { visible: Pref.noteLocked && foot.waiting > 0; text: foot.waiting === 1 ? "1 notification" : foot.waiting + " notifications"; font.pixelSize: 16; color: "#c4cddd"; bottomPadding: 10 }
        T { text: Qt.formatTime(parent.now, Shell.clock24 ? "HH:mm" : "h:mm AP"); visible: Pref.lockClock !== "none"; font.pixelSize: foot.tall; font.weight: Pref.lockClock === "thin" ? Font.Normal : Font.DemiBold; font.letterSpacing: -foot.tall * .032; color: "#f6f8fc" }
        T { visible: Pref.lockClock !== "none"; text: Qt.formatDate(parent.now, "dddd, MMMM d"); font.pixelSize: 18; color: "#c4cddd" }
    }

    // An alarm can be stopped without opening the laptop.
    Press {
        visible: Desk.ringing !== ""; label: Desk.ringing === "timer" ? "Stop the timer" : Desk.ringing === "reminder" ? "OK" : "Stop the alarm"
        width: stop.implicitWidth + 76; height: 56; radius: 28; anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: l.height * .08 }
        onClicked: Desk.hush()
        Rectangle { anchors.fill: parent; radius: 28; color: "#dfe5ef"; opacity: parent.hovered ? .88 : 1 }
        Glyph { name: "alarm"; size: 22; color: "#07101f"; x: 24; anchors.verticalCenter: parent.verticalCenter }
        T { id: stop; text: parent.label; x: 54; font.pixelSize: 17; font.weight: Font.DemiBold; color: "#07101f"; anchors.verticalCenter: parent.verticalCenter }
    }

    // Asks for whichever was set: a PIN pad or a password box. "Forgot" goes to the account password.
    Rectangle {
        id: panel
        width: 300; height: inner.implicitHeight + 48; radius: 20
        anchors { right: parent.right; rightMargin: l.width * .061; verticalCenter: parent.verticalCenter }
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
            T { visible: l.byPin && Account.trial; text: "Trial PIN: 1234"; color: "#c4cddd"; anchors.horizontalCenter: parent.horizontalCenter }
            T { visible: !l.byPin; text: "Forgot it? Reset it at bmcplus.tv on your phone. Then type the new one here while this laptop is online."; color: "#c4cddd"; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter }
            Press {
                label: l.byPin ? "Forgot your PIN?" : "Back to PIN"; visible: Account.usesPin && !Account.trial
                width: sw.implicitWidth + 12; height: 24; anchors.horizontalCenter: parent.horizontalCenter
                onClicked: { l.byPin = !l.byPin; l.forgot = !l.byPin; l.typed = ""; l.problem = ""; l.byPin ? l.forceActiveFocus() : pw.forceActiveFocus() }
                T { id: sw; text: parent.label; color: "#c4cddd"; anchors.centerIn: parent }
            }
        }
    }
}
