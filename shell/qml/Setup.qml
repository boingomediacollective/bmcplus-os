import QtQuick
import QtQuick.Effects
import BMC.System
// First-time setup, from the intro to the founder card.
Item {
    id: s
    readonly property string step: Shell.stage
    readonly property var order: ["access", "place", "check", "signin", "user", "pin", "look", "dock"]
    property string problem
    property string unlockKind: "pin"
    onStepChanged: { problem = ""; Qt.callLater(place) }
    function place() {
        const f = { user: uname, pin: pin }[step]
        if (step === "signin") bmc.begin(); else if (f) f.forceActiveFocus(); else s.forceActiveFocus()
    }
    function signedIn() {
        if (!uname.text) uname.text = Session.name.toLowerCase().replace(/[^a-z0-9._-]/g, "").slice(0, 20)
        Shell.stage = "user"
    }
    function takeName() { problem = Account.takeUsername(uname.text); problem ? Audio.play("error") : Shell.stage = "pin" }
    function takePin() { problem = ""; Account.keep(bmc.password, unlockKind === "pin" ? pin.text : "", Session.userId, Session.email) }
    Connections {
        target: Account
        enabled: s.step === "pin"
        function onAnswered(why) { if (why) { s.problem = why; Audio.play("error") } else { bmc.clear(); pin.text = ""; Desk.lockOnStart(true); Shell.stage = "look" } }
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
                Btn { id: startBtn; label: "Set up this laptop"; big: true; main: true; onClicked: Shell.stage = "access" }
                Btn { visible: Sys.fromUsb; label: "Look around without signing in"; big: true; onClicked: Shell.skipSetup() }
            }
            T { visible: Tune.hasReader; text: "Windows key, Ctrl and Enter reads the screen aloud"; font.pixelSize: 14; color: "#c8d3e8"; topPadding: 14; anchors.horizontalCenter: parent.horizontalCenter }
        }
        Keys.onReturnPressed: Shell.stage = "access"
    }
    Keys.onReturnPressed: if (step === "intro") Shell.stage = "access"; else if (step === "ready") Shell.enter()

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
        Rectangle {      // more below
            z: 1; visible: flick.contentHeight - flick.height - flick.contentY > 4
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 } height: 72; bottomLeftRadius: 19; bottomRightRadius: 19
            gradient: Gradient { GradientStop { position: 0; color: Qt.alpha(Theme.solid, 0) } GradientStop { position: .75; color: Theme.solid } }
            Press { label: "More below"; width: more.implicitWidth + 24; height: 28; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 8 } onClicked: flick.contentY = flick.contentHeight - flick.height; T { id: more; text: "More below"; font.weight: Font.Medium; anchors.centerIn: parent } }
        }
        Flickable {      // large text can make a step taller than the screen
            id: flick
            anchors.fill: parent; contentHeight: col.implicitHeight + 64; clip: true; interactive: contentHeight > height + 1; boundsBehavior: Flickable.StopAtBounds
            Column {
                id: col
                x: 36; y: 32; width: parent.width - 72; spacing: 0
                Item {
                    width: parent.width; height: 24
                    Row {
                        spacing: 6; Accessible.role: Accessible.StaticText; Accessible.name: "Step " + (s.order.indexOf(card.name) + 1) + " of " + s.order.length
                        Repeater { model: s.order.length; Rectangle { required property int index; width: 22; height: 4; radius: 2; color: index <= s.order.indexOf(card.name) ? (Theme.light ? "#0b57d0" : "#8cc0ff") : Theme.fill2 } }
                    }
                    Press { visible: card.back; label: "Back"; width: bt.implicitWidth; height: 22; y: -8; anchors.right: parent.right; onClicked: Shell.stage = s.order[s.order.indexOf(card.name) - 1]; T { id: bt; text: "Back"; font.weight: Font.Medium } }
                }
                T { text: card.title; font.pixelSize: 30; font.weight: Font.DemiBold; font.letterSpacing: -.9; bottomPadding: 6; width: parent.width; wrapMode: Text.WordWrap; Accessible.role: Accessible.Heading; Accessible.name: text }
                T { visible: card.about; text: card.about; quiet: true; width: parent.width; wrapMode: Text.WordWrap; bottomPadding: 14 }
                Column { id: body; width: parent.width; spacing: 0 }
            }
        }
    }
    component Label: T { font.weight: Font.DemiBold; topPadding: 12; bottomPadding: 7 }
    component Problem: T { text: s.problem || " "; color: Theme.error; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap; topPadding: 10; bottomPadding: 12; Accessible.role: Accessible.AlertMessage }

    Card {
        name: "access"; title: "Make it comfortable"; about: "Set up seeing, hearing and typing first. Everything changes right away, and more is in Settings, Accessibility."; width: 560
        OptSlide { title: "Text size"; key: "textScale"; from: 85; to: 150; step: 5 }
        OptSwitch { title: "Stronger contrast"; info: "Brighter text, solid panels and clear edges."; key: "contrast" }
        OptChips { title: "Pointer size"; options: [{ id: "24", name: "Normal" }, { id: "36", name: "Large" }, { id: "48", name: "Larger" }, { id: "72", name: "Huge" }]; value: "" + Pref.cursorSize; onPicked: id => Pref.cursorSize = parseInt(id) }
        OptChips { title: "Animations"; options: [{ id: "off", name: "Off" }, { id: "quick", name: "Quick" }, { id: "smooth", name: "Smooth" }]; value: Theme.motion; onPicked: id => Shell.motion = id }
        OptPick { title: "Color filter"; info: "For when some colors are hard to tell apart."; key: "filter"; options: [{ id: "off", name: "None" }, { id: "red", name: "Red is hard to see" }, { id: "green", name: "Green is hard to see" }, { id: "blue", name: "Blue is hard to see" }, { id: "gray", name: "Black and white" }, { id: "invert", name: "Inverted" }] }
        OptSwitch { visible: Tune.hasReader; title: "Read the screen aloud"; key: "reader" }
        OptSwitch { visible: Tune.hasScreenKeys; title: "Keyboard on the screen"; info: "Shows when you pick a text field."; key: "screenKeys" }
        OptSwitch { title: "Sticky keys"; info: "Press Shift or Ctrl first, then the other key."; key: "sticky" }
        OptSwitch { title: "Flash the screen for notifications"; key: "flash" }
        Item { width: 1; height: 16 }
        Btn { width: parent.width; big: true; main: true; label: "Continue"; onClicked: Shell.stage = "place" }
    }
    Card {
        id: placeCard
        name: "place"; title: "Keyboard and time"; about: "So keys type what they say and the clock is right."; width: 520; back: true
        property string say
        readonly property var layouts: visible ? Tune.keyboardLayouts() : []
        onVisibleChanged: if (visible) Machine.refresh()
        OptPick { title: "Keyboard"; options: placeCard.layouts; value: Pref.layouts[0]; onPicked: id => Pref.layouts = [id].concat(Pref.layouts.slice(1).filter(l => l !== id)) }
        Line { title: "Try it"; Field { label: "Try typing here"; hint: "Type something"; width: 230; height: 36; big: 14 } }
        OptPick { title: "Time zone"; options: Machine.zones.map(z => ({ id: z, name: z.replace(/_/g, " ").replace("/", ", ") })); value: Machine.zone; onPicked: id => placeCard.say = Machine.choose("zone", id) }
        Tell { visible: placeCard.say !== ""; text: placeCard.say; color: Theme.error }
        OptSwitch { title: "24-hour clock"; on: Shell.clock24; onFlipped: v => Shell.clock24 = v }
        OptSwitch { title: "Weeks start on Monday"; key: "weekMonday" }
        Item { width: 1; height: 16 }
        Btn { width: parent.width; big: true; main: true; label: "Continue"; onClicked: Shell.stage = "check" }
    }
    Card {
        name: "check"; back: true; title: "Checking this laptop"; about: "bmcOS fits itself to the hardware it finds."; width: 480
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
        name: "signin"; back: true; title: "Sign in"; about: "Use your BMC+ account, the same one as bmcplus.tv."
        SignIn { id: bmc; width: parent.width; onDone: s.signedIn() }
    }
    Card {
        name: "user"; back: true; title: "Choose your username"; about: "You’ll see it on this laptop." + (!Sys.keeps ? " It’s forgotten when the USB restarts." : "")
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
        T { visible: s.unlockKind === "pw"; topPadding: 16; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "You’ll unlock with your BMC+ password." }
        Problem {}
        Btn { width: parent.width; big: true; main: true; label: "Continue"; enabled: !Account.busy; onClicked: s.takePin() }
    }
    Card {
        name: "look"; title: "Make it yours"; about: "Everything changes as you pick. It all stays in Settings."; width: 480
        LookPicker { width: parent.width; owns: true; onWants: chooser.open() }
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
            Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: 12
                Btn { label: "Enter bmcOS"; big: true; main: true; onClicked: Shell.enter() }
                Btn { label: "Show me around first"; big: true; onClicked: { Shell.enter(); Shell.lookAround() } } }
        }
    }
    PicChooser { id: chooser; many: true; title: "Choose pictures"; onPicked: paths => { if (!paths.length) return; Shell.waiting = true; Store.addWalls(paths) } }
}
