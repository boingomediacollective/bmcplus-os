import QtQuick
import BMC.System
// After sleep, ten quiet minutes, or Windows key + L.
Item {
    id: l
    property string typed
    property string problem
    property bool byPin: Account.usesPin
    focus: true
    Component.onCompleted: forceActiveFocus()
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
    Rectangle {
        id: panel
        width: Math.min(500, l.width * .35); height: Math.min(690, l.height * .8); radius: 24
        x: l.width * .927 - width; anchors.verticalCenter: parent.verticalCenter
        color: Qt.rgba(.05, .07, .115, .8); border.color: Qt.rgba(1, 1, 1, .16)
        readonly property real key: Math.min(96, (height - 260) / 4.5)
        SequentialAnimation { id: shake; loops: 2; NumberAnimation { target: inner; property: "x"; from: 0; to: 9; duration: 45 } NumberAnimation { target: inner; property: "x"; to: -9; duration: 70 } NumberAnimation { target: inner; property: "x"; to: 0; duration: 45 } }
        Item {
            id: inner; width: parent.width; height: parent.height
            Column {
                anchors.centerIn: parent; spacing: panel.key * .24
                T { text: l.byPin ? "Enter your PIN" : "Enter your password"; font.pixelSize: 24; font.weight: Font.DemiBold; color: "#f6f8fc"; anchors.horizontalCenter: parent.horizontalCenter }
                Row {
                    visible: l.byPin; spacing: 20; anchors.horizontalCenter: parent.horizontalCenter
                    Accessible.role: Accessible.StaticText; Accessible.name: l.typed.length + " of " + Account.pinLength + " numbers"
                    Repeater { model: Account.pinLength; Rectangle { required property int index; width: 16; height: 16; radius: 8; color: index < l.typed.length ? "white" : "transparent"; border.width: 1.5; border.color: "#aab6ca" } }
                }
                Field { id: pw; visible: !l.byPin; label: "Password"; secret: true; width: panel.width - 90; onVisibleChanged: if (visible) forceActiveFocus(); onAccepted: l.open(text) }
                T { text: l.problem || " "; color: "#ffc2c8"; font.weight: Font.Medium; anchors.horizontalCenter: parent.horizontalCenter; Accessible.role: Accessible.AlertMessage }
                Btn { visible: !l.byPin; label: "Unlock"; big: true; main: true; width: panel.width - 90; onClicked: l.open(pw.text) }
                Grid {
                    visible: l.byPin; columns: 3; rowSpacing: 12; columnSpacing: 30; anchors.horizontalCenter: parent.horizontalCenter
                    Repeater {
                        model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "erase"]
                        Press {
                            id: k
                            required property string modelData
                            width: panel.key; height: panel.key; radius: width / 2; enabled: modelData !== ""; activeFocusOnTab: false
                            label: modelData === "erase" ? "Delete" : modelData
                            onClicked: { modelData === "erase" ? l.typed = l.typed.slice(0, -1) : l.press(modelData); l.forceActiveFocus() }
                            Rectangle { visible: k.modelData !== "" && k.modelData !== "erase"; anchors.fill: parent; radius: width / 2; color: Qt.rgba(1, 1, 1, k.down ? .32 : k.hovered ? .18 : .09); border.color: Qt.rgba(1, 1, 1, .14) }
                            T { visible: k.modelData !== "erase"; text: k.modelData; font.pixelSize: panel.key * .36; color: "white"; anchors.centerIn: parent }
                            Glyph { visible: k.modelData === "erase"; name: "erase"; size: 28; color: "#f6f8fc"; anchors.centerIn: parent }
                        }
                    }
                }
                Press {
                    label: l.byPin ? "Use password instead" : "Use PIN instead"; visible: l.byPin || Account.usesPin
                    width: sw.implicitWidth + 16; height: 30; anchors.horizontalCenter: parent.horizontalCenter
                    onClicked: { l.byPin = !l.byPin; l.typed = ""; l.problem = ""; if (l.byPin) l.forceActiveFocus() }
                    T { id: sw; text: parent.label; color: "#c4cddd"; font.pixelSize: 15; anchors.centerIn: parent }
                }
            }
        }
    }
}
