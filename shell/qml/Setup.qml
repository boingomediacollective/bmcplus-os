import QtQuick
import QtQuick.Effects
import BMC.System
// First-time setup, from the intro to the founder card.
Item {
    id: s
    readonly property string step: Shell.stage
    readonly property var order: ["check", "signin", "user", "pin", "look", "dock"]
    property string problem
    property string unlockKind: "pin"
    onStepChanged: { problem = ""; Qt.callLater(place) }
    function place() {
        const f = { signin: email, user: uname, pin: pin }[step]
        if (f) f.forceActiveFocus(); else s.forceActiveFocus()
    }
    function signIn() { problem = Account.signIn(email.text, pass.text); problem ? Audio.play("error") : Shell.stage = "user" }
    function takeName() { problem = Account.takeUsername(uname.text); problem ? Audio.play("error") : Shell.stage = "pin" }
    function takePin() {
        if (unlockKind === "pw") { Account.usePassword(); Shell.stage = "look"; return }
        problem = Account.setPin(pin.text); problem ? Audio.play("error") : Shell.stage = "look"
    }
    focus: true
    Component.onCompleted: place()

    Wall { anchors.fill: parent; drifts: false; visible: s.step !== "intro" }

    // The intro: the glass plus turns into place as the light comes up.
    Item {
        id: intro
        anchors.fill: parent; visible: s.step === "intro"
        property real go: 0
        NumberAnimation on go { running: intro.visible; from: 0; to: 1; duration: Theme.full ? 3600 : 2200; easing.type: Easing.OutQuint }
        Rectangle { anchors.fill: parent; color: "black" }
        Image {   // glow
            anchors.centerIn: plus; width: 1500; height: 1200; opacity: intro.go
            source: "image://glow/0d3aa8"
        }
        Image {
            id: plus
            readonly property real side: Math.min(560, s.height * .62)
            width: side; height: side; anchors.horizontalCenter: parent.horizontalCenter; y: s.height * .366 - side / 2
            source: Theme.pic("art/plus-front.png"); fillMode: Image.PreserveAspectFit; mipmap: true
            opacity: Math.min(1, intro.go * 2.5); scale: 2.3 - 1.3 * intro.go; rotation: -34 * (1 - intro.go)
        }
        Column {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: s.height * .06 } spacing: 6
            opacity: Math.max(0, (intro.go - .9) * 10)
            T { text: "Welcome to bmcOS"; font.pixelSize: 46; font.weight: Font.DemiBold; font.letterSpacing: -1.6; color: "white"; anchors.horizontalCenter: parent.horizontalCenter }
            T { text: "Founders Edition"; font.pixelSize: 18; color: "#c8d3e8"; anchors.horizontalCenter: parent.horizontalCenter; bottomPadding: 16 }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 12
                Btn { id: startBtn; label: "Set up this laptop"; big: true; main: true; onClicked: Shell.stage = "check" }
                Btn { label: "Skip to the desktop"; big: true; onClicked: Shell.skipSetup() }
            }
        }
        Keys.onReturnPressed: Shell.stage = "check"
    }
    Keys.onReturnPressed: if (step === "intro") Shell.stage = "check"; else if (step === "ready") Shell.enter()

    component Card: Glass {
        id: card
        property string name
        property string title
        property string about
        property bool back: false
        default property alias content: body.data
        visible: s.step === name
        tint: Theme.panel; radius: 20
        x: Math.max(24, s.width * .0625); width: 400
        height: Math.min(col.implicitHeight + 64, s.height - 24)
        y: (s.height - height) / 2
        Column {
            id: col
            x: 36; y: 32; width: parent.width - 72; spacing: 0
            Item {
                width: parent.width; height: 24
                Row {
                    spacing: 6; Accessible.role: Accessible.StaticText; Accessible.name: "Step " + (s.order.indexOf(card.name) + 1) + " of 6"
                    Repeater { model: 6; Rectangle { required property int index; width: 26; height: 4; radius: 2; color: index <= s.order.indexOf(card.name) ? (Theme.light ? "#0b57d0" : "#8cc0ff") : Theme.fill2 } }
                }
                Press { visible: card.back; label: "Back"; width: bt.implicitWidth; height: 22; y: -8; anchors.right: parent.right; onClicked: Shell.stage = s.order[s.order.indexOf(card.name) - 1]; T { id: bt; text: "Back"; font.weight: Font.Medium } }
            }
            T { text: card.title; font.pixelSize: 30; font.weight: Font.DemiBold; font.letterSpacing: -.9; bottomPadding: 6 }
            T { visible: card.about; text: card.about; quiet: true; width: parent.width; wrapMode: Text.WordWrap; bottomPadding: 14 }
            Column { id: body; width: parent.width; spacing: 0 }
        }
    }
    component Label: T { font.weight: Font.DemiBold; topPadding: 12; bottomPadding: 7 }
    component Problem: T { text: s.problem || " "; color: Theme.error; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap; topPadding: 10; bottomPadding: 12; Accessible.role: Accessible.AlertMessage }

    Card {
        name: "check"; title: "Checking this laptop"; about: "bmcOS fits itself to the hardware it finds."; width: 480
        Repeater {
            model: [["Laptop", Sys.hardware.laptop], ["Processor", Sys.hardware.processor], ["Graphics", Sys.hardware.graphics], ["Memory", Sys.hardware.memory + " GB"],
                    ["Storage", Sys.hardware.storage > 0 ? Sys.hardware.storage + " GB" : "None built in"], ["Screen", Sys.hardware.screen || Screen.width + " by " + Screen.height]]
            Item {
                required property var modelData
                width: parent.width; height: 38
                Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
                T { text: parent.modelData[0]; quiet: true; anchors.verticalCenter: parent.verticalCenter }
                T { text: parent.modelData[1]; font.weight: Font.Medium; anchors { right: parent.right; verticalCenter: parent.verticalCenter } width: parent.width - 100; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight }
            }
        }
        Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
        T { topPadding: 16; font.pixelSize: 16; font.weight: Font.DemiBold; text: (Theme.full ? "Full" : "Light") + " look" + ((Theme.full ? "full" : "light") === (Sys.lightPicked ? "light" : "full") ? " picked for you" : "") }
        T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; topPadding: 4; bottomPadding: 12; text: Theme.full ? "Live blur, longer motion and a slowly moving background." : "Same design with still glass and quick motion, so more memory stays free for your apps." }
        Chips { options: [{ id: "light", name: "Light" }, { id: "full", name: "Full" }]; value: Shell.effects; onPicked: id => Shell.effects = id }
        Item { width: 1; height: 20 }
        Btn { width: parent.width; big: true; main: true; label: "Continue"; onClicked: Shell.stage = "signin" }
    }
    Card {
        name: "signin"; title: "Sign in"
        Label { text: "BMC+ email" }
        Field { id: email; label: "BMC+ email"; width: parent.width; onAccepted: pass.forceActiveFocus() }
        Label { text: "Password" }
        Field { id: pass; label: "Password"; secret: true; width: parent.width; onAccepted: s.signIn() }
        Problem {}
        Btn { width: parent.width; big: true; main: true; label: "Sign in"; onClicked: s.signIn() }
        T { topPadding: 18; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "This version uses a test account, not your real one:\n" + Account.testEmail + "\nPassword: " + Account.testPassword }
        Item { width: 1; height: 12 }
        Btn { label: "Fill it in for me"; onClicked: { email.text = Account.testEmail; pass.text = Account.testPassword; pass.forceActiveFocus() } }
    }
    Card {
        name: "user"; title: "Choose your username"; about: "You’ll see it on this laptop. It’s forgotten when the USB restarts."
        Label { text: "Username" }
        Field { id: uname; label: "Username"; width: parent.width; onAccepted: s.takeName() }
        T {
            topPadding: 8; readonly property string why: uname.text ? Account.usernameProblem(uname.text) : ""
            width: parent.width; wrapMode: Text.WordWrap
            text: !uname.text ? " " : why || uname.text.trim().toLowerCase() + " is available."; color: why ? Theme.error : Theme.good
        }
        Item { width: 1; height: 16 }
        Btn { width: parent.width; big: true; main: true; label: "Use this username"; onClicked: s.takeName() }
    }
    Card {
        name: "pin"; title: "Pick a quick unlock"; about: "You’ll use this when the laptop wakes up. A PIN can be 4, 6 or 8 numbers."
        Chips { options: [{ id: "pin", name: "PIN" }, { id: "pw", name: "Password" }]; value: s.unlockKind; onPicked: id => { s.unlockKind = id; s.problem = ""; if (id === "pin") pin.forceActiveFocus() } }
        Label { visible: s.unlockKind === "pin"; text: "New PIN" }
        Field { id: pin; visible: s.unlockKind === "pin"; label: "New PIN"; secret: true; numbers: true; width: parent.width; onAccepted: s.takePin() }
        T { visible: s.unlockKind === "pw"; topPadding: 16; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "You’ll unlock with the password you just signed in with." }
        Problem {}
        Btn { width: parent.width; big: true; main: true; label: "Continue"; onClicked: s.takePin() }
    }
    Card {
        name: "look"; title: "Make it yours"; about: "Everything changes as you pick. It all stays in Settings."; width: 480; back: true
        LookPicker { width: parent.width }
        Item { width: 1; height: 20 }
        Btn { width: parent.width; big: true; main: true; label: "Continue"; onClicked: Shell.stage = "dock" }
    }
    Card {
        name: "dock"; title: "Set up your dock"; about: "This is your real dock. Watch it change."; width: 600; back: true
        DockPicker { width: parent.width }
        Item { width: 1; height: 16 }
        Btn { width: parent.width; big: true; main: true; label: "Finish"; onClicked: { Audio.play("click"); Shell.stage = "ready" } }
    }
    DockBar {
        visible: s.step === "dock"; preview: true
        x: Shell.dockLeft ? 12 : Math.max((s.width - width) / 2, 720); y: Shell.dockLeft ? (s.height - height) / 2 : s.height - height - 12
        z: -1 + (Shell.dockLeft ? 2 : 1)
    }

    Item {
        anchors.fill: parent; visible: s.step === "ready"
        Rectangle { anchors.fill: parent; color: "#02040a"; opacity: .86 }
        Column {
            anchors.centerIn: parent; spacing: 0
            Rectangle { id: corners; width: 520; height: 310; radius: 22; visible: false; layer.enabled: true; layer.smooth: true }
            Rectangle {
                id: founder
                width: 520; height: 310; radius: 22; anchors.horizontalCenter: parent.horizontalCenter; clip: true
                layer.enabled: true; layer.smooth: true; layer.effect: MultiEffect { maskEnabled: true; maskSource: corners; maskThresholdMin: .5; maskSpreadAtMin: 1 }
                border.color: Qt.rgba(.89, .91, .96, .34)
                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#06080d" } GradientStop { position: .8; color: "#1b2130" } }
                Image { source: Theme.pic("art/plus-crystal.png"); width: 380; height: 380; x: 210; y: -60; sourceSize: Qt.size(760, 760) }
                T { x: 28; y: 26; text: "Boingo Media\nCollective"; font.pixelSize: 16; color: "#c5cedd" }
                Column {
                    x: 28; anchors { bottom: parent.bottom; bottomMargin: 24 }
                    T { text: Account.displayName; font.pixelSize: 34; font.weight: Font.DemiBold; font.letterSpacing: -1; color: "#f1f4f9" }
                    T { text: "Founders Edition"; font.pixelSize: 16; color: "#c5cedd" }
                }
                transform: Rotation { origin.x: 260; origin.y: 155; axis { x: 0; y: 1; z: 0 } angle: 0; NumberAnimation on angle { running: s.step === "ready"; from: -70; to: 0; duration: Theme.full ? 1300 : 700; easing.type: Easing.OutQuint } }
            }
            T { text: "You’re all set, " + Account.displayName; font.pixelSize: 44; font.weight: Font.DemiBold; font.letterSpacing: -1.5; color: "white"; topPadding: 40; bottomPadding: 22; anchors.horizontalCenter: parent.horizontalCenter }
            Btn { label: "Enter bmcOS"; big: true; main: true; anchors.horizontalCenter: parent.horizontalCenter; onClicked: Shell.enter() }
        }
    }
}
