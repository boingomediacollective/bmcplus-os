import QtQuick
import QtQuick.Window
import QtMultimedia
import BMC.System
import "talk.js" as Say
// A call: the other founder or their screen, large; myself in the corner; and the buttons.
Window {
    id: w
    property bool small: false         // put away; the strip at the top of the screen stays
    readonly property var c: Talk.call
    readonly property var me: c.me ?? ({})
    readonly property var them: c.them ?? ({})
    readonly property bool talking: c.stage === "talking"
    readonly property string who: Say.first(Talk.other.name)
    readonly property string help: c.help ?? ""
    readonly property bool helping: help === "theirs"
    readonly property bool full: visibility === Window.FullScreen
    property real now: Date.now()
    signal put()
    title: "Call with " + (Talk.other.name ?? ""); color: "#05070c"
    width: Math.min(1040, Screen.width - 60); height: Math.min(660, Screen.height - 110); minimumWidth: 560; minimumHeight: 400
    visible: !small
    onClosing: e => { e.accepted = false; put() }
    onActiveChanged: if (!active) hand.letGo()
    onHelpingChanged: { if (helping) stage.forceActiveFocus(); else hand.letGo() }
    Component.onCompleted: Desk.windowIcon(w, Theme.pic("icons/hub.png"))
    Timer { interval: 1000; repeat: true; running: w.talking; triggeredOnStart: true; onTriggered: w.now = Date.now() }
    function flipFull() { full ? showNormal() : showFullScreen() }

    // Buttons go away while nothing moves, so a picture can be seen whole.
    property bool awake: true
    readonly property bool calm: talking && (them.screen || them.camera) && !share.shown && !gear.shown && !keys.activeFocusInside
    readonly property bool shown: awake || !calm
    HoverHandler { onPointChanged: { w.awake = true; rest.restart() } }
    Timer { id: rest; interval: 3200; running: true; onTriggered: w.awake = bar.hoveredNow }

    component Moving: Item {
        id: m
        property alias source: v.source
        property bool on: false
        property bool fill: false
        property bool mirror: false
        readonly property rect picture: o.contentRect
        readonly property bool live: on && v.size.width > 0
        TalkView { id: v; talk: m.on ? Talk : null; to: o.videoSink }
        VideoOutput { id: o; anchors.fill: parent; visible: m.live; fillMode: m.fill ? VideoOutput.PreserveAspectCrop : VideoOutput.PreserveAspectFit; transform: Scale { xScale: m.mirror ? -1 : 1; origin.x: o.width / 2 } }
    }

    // ---- The stage ----
    Item {
        id: stage
        anchors.fill: parent; focus: true
        Keys.onPressed: e => {
            if (w.helping) { e.accepted = true; if (!e.isAutoRepeat) hand.key(Talk.keyOf(e.nativeScanCode), true); return }
            if (e.key === Qt.Key_M) Talk.tell("mic", { on: !w.me.mic })
            else if (e.key === Qt.Key_V) Talk.tell("camera", { on: !w.me.camera })
            else if (e.key === Qt.Key_F || e.key === Qt.Key_F11) w.flipFull()
            else if (e.key === Qt.Key_Escape && w.full) w.showNormal()
            else return
            e.accepted = true
        }
        Keys.onReleased: e => { if (w.helping) { e.accepted = true; if (!e.isAutoRepeat) hand.key(Talk.keyOf(e.nativeScanCode), false) } }

        Moving { id: screen; anchors.fill: parent; anchors.bottomMargin: w.helping ? 104 : 0; source: "screen"; on: !!w.them.screen }
        Moving { id: face; anchors.fill: parent; source: "them"; on: !!w.them.camera && !w.them.screen; fill: true }
        Column {
            visible: !screen.live && !face.live; anchors.centerIn: parent; anchors.verticalCenterOffset: ask.visible ? 50 : -40; spacing: 18
            TalkFace { name: Talk.other.name ?? ""; size: 124; level: w.talking ? Talk.theirLevel : 0; anchors.horizontalCenter: parent.horizontalCenter }
            T { text: Talk.other.name ?? ""; color: "#f1f4f9"; font.pixelSize: 26; font.weight: Font.DemiBold; anchors.horizontalCenter: parent.horizontalCenter }
            T { visible: text; color: "#abb6c8"; font.pixelSize: 15; anchors.horizontalCenter: parent.horizontalCenter; text: w.c.stage === "calling" ? (w.c.asksHelp ? "Calling to ask for help…" : "Calling…") : w.them.screen ? "Their screen is on its way…" : "" }
        }

        // The helper's pointer and wheel.
        MouseArea {
            id: hand
            readonly property rect on: screen.picture
            property var held: []
            property point to
            visible: w.helping && screen.live; x: screen.x + on.x; y: screen.y + on.y; width: on.width; height: on.height
            hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            readonly property var codes: ({ [Qt.LeftButton]: 272, [Qt.RightButton]: 273, [Qt.MiddleButton]: 274 })
            function send(i) { Talk.tell("input", { input: i }) }
            function there() { pace.stop(); send({ move: [Math.max(0, Math.min(1, to.x / width)), Math.max(0, Math.min(1, to.y / height))] }) }
            function key(code, down) { if (code < 1 || code > 247) return; const was = held.includes(code); if (down === was) return; held = down ? held.concat([code]) : held.filter(k => k !== code); send({ key: [code, down] }) }
            function letGo() { for (const k of held) send(k > 255 ? { button: [k, false] } : { key: [k, false] }); held = [] }
            Timer { id: pace; interval: 16; onTriggered: hand.there() }
            onPositionChanged: e => { to = Qt.point(e.x, e.y); if (!pace.running) pace.start() }
            onPressed: e => { stage.forceActiveFocus(); to = Qt.point(e.x, e.y); there(); const b = codes[e.button]; held = held.concat([b]); send({ button: [b, true] }) }
            onReleased: e => { to = Qt.point(e.x, e.y); there(); const b = codes[e.button]; held = held.filter(k => k !== b); send({ button: [b, false] }) }
            onCanceled: letGo()
            onWheel: e => send({ wheel: [-e.angleDelta.x / 8, -e.angleDelta.y / 8] })
        }
    }

    // Their face beside their screen, and mine.
    Column {
        spacing: 10; anchors { right: parent.right; rightMargin: 16; bottom: parent.bottom; bottomMargin: w.shown || w.helping ? 116 : 16 }
        Behavior on anchors.bottomMargin { NumberAnimation { duration: Theme.quick; easing.type: Easing.OutCubic } }
        component Inset: Rectangle { width: Math.max(150, w.width * .17); height: width * 9 / 16; radius: 10; color: "#10141f"; border.color: Qt.rgba(1, 1, 1, .18); border.width: 1; clip: true }
        Inset { visible: !!w.them.camera && !!w.them.screen; Moving { anchors { fill: parent; margins: 1 } source: "them"; on: parent.visible; fill: true } }
        Inset { visible: !!w.me.camera; Moving { anchors { fill: parent; margins: 1 } source: "me"; on: parent.visible; fill: true; mirror: true } }
    }

    // ---- What is going on ----
    Rectangle {
        visible: opacity > 0; opacity: w.shown ? 1 : 0; x: 16; y: 16; height: 34; radius: 9; width: status.implicitWidth + 24; color: Qt.rgba(.02, .03, .05, .72)
        Behavior on opacity { NumberAnimation { duration: Theme.quick } }
        Row {
            id: status
            anchors.centerIn: parent; spacing: 10
            T { text: Talk.other.name ?? ""; color: "#f1f4f9"; font.weight: Font.DemiBold }
            T { visible: w.talking; text: Say.span(Math.max(0, (w.now - (w.c.since ?? w.now)) / 1000)); color: "#c3cbd8"; font.features: { "tnum": 1 } }
            Glyph { visible: w.talking && w.them.mic === false; name: "mic-off"; size: 16; color: "#ffc2c8"; anchors.verticalCenter: parent.verticalCenter }
            T { visible: text; color: "#ffd9a0"; text: w.c.lost ? "Reconnecting…" : w.c.poor ? "Weak connection, picture made smaller" : "" }
        }
    }
    // Asking and letting in.
    Rectangle {
        id: ask
        readonly property var says: ({
            askedme: [w.who + " wants to help on your laptop", "They’ll see your whole screen and can use your mouse and keyboard. You can stop it at any time.", "Let " + w.who + " in", () => Talk.letIn()],
            offeredme: [w.who + " wants your help", "You’ll use their mouse and keyboard from here. They can stop it at any time.", "Help " + w.who, () => Talk.tell("help", { say: "yes" })],
            asked: ["Waiting for " + w.who, "Nothing happens on their laptop until they let you in.", "", null],
            offered: ["Waiting for " + w.who, "They need to accept before they can use your laptop.", "", null] })[w.help]
        visible: !!says; anchors.horizontalCenter: parent.horizontalCenter; y: 64; width: Math.min(460, parent.width - 40); height: words.implicitHeight + 36; radius: 14; color: "#10141f"; border.color: Qt.rgba(1, 1, 1, .18)
        Accessible.role: Accessible.AlertMessage; Accessible.name: says ? says[0] + ". " + says[1] : ""
        Column {
            id: words
            x: 18; y: 18; width: parent.width - 36; spacing: 6
            T { text: ask.says?.[0] ?? ""; color: "#f1f4f9"; font.pixelSize: 17; font.weight: Font.DemiBold; width: parent.width; wrapMode: Text.WordWrap }
            T { text: ask.says?.[1] ?? ""; color: "#abb6c8"; width: parent.width; wrapMode: Text.WordWrap; bottomPadding: 6 }
            Row { spacing: 8; anchors.right: parent.right
                CallWord { label: ask.says?.[3] ? "Not now" : "Cancel"; onClicked: Talk.tell("help", { say: "no" }) }
                CallWord { visible: !!ask.says?.[3]; label: ask.says?.[2] ?? ""; main: true; onClicked: ask.says[3]() } }
        }
    }
    Rectangle {
        id: note
        visible: opacity > 0; opacity: 0; anchors.horizontalCenter: parent.horizontalCenter; y: 64; width: Math.min(parent.width - 40, nt.implicitWidth + 32); height: nt.implicitHeight + 20; radius: 10; color: "#e6ebf4"
        T { id: nt; anchors.centerIn: parent; width: Math.min(implicitWidth, w.width - 72); wrapMode: Text.WordWrap; color: "#07101f"; font.weight: Font.Medium; Accessible.role: Accessible.AlertMessage; Accessible.name: text }
        Timer { id: fade; interval: 4500; onTriggered: note.opacity = 0 }
        function say(t) { nt.text = t; opacity = 1; fade.restart() }
        Connections { target: Talk; function onOops(why) { note.say(why) } function onHelpOver(no) { note.say(no ? w.who + " said not now." : "Helping has stopped.") } }
    }

    // ---- Buttons ----
    Rectangle {
        id: bar
        readonly property bool hoveredNow: over.hovered
        width: parent.width; height: 104; y: w.shown || w.helping ? parent.height - height : parent.height
        Behavior on y { NumberAnimation { duration: Theme.quick; easing.type: Easing.OutCubic } }
        gradient: Gradient { GradientStop { position: 0; color: w.helping ? "#0b0f18" : "transparent" } GradientStop { position: 1; color: w.helping ? "#0b0f18" : Qt.rgba(0, 0, 0, .85) } }
        HoverHandler { id: over }
        FocusScope {
            id: keys
            readonly property bool activeFocusInside: activeFocus
            anchors.centerIn: parent; width: row.width; height: row.height
            Row {
                id: row
                spacing: w.width > 800 ? 14 : 4
                CallBtn { icon: on ? "mic" : "mic-off"; on: !!w.me.mic; label: on ? "Mute" : "Unmute"; onClicked: Talk.tell("mic", { on: !on }) }
                CallBtn { icon: on ? "video" : "video-off"; on: !!w.me.camera; label: "Camera"; Accessible.name: on ? "Turn the camera off" : "Turn the camera on"; onClicked: Talk.tell("camera", { on: !on }) }
                CallBtn { enabled: w.talking; icon: "share"; lit: !!w.me.screen; label: lit ? "Stop" : "Share"; Accessible.name: lit ? "Stop sharing your screen" : "Share your screen"; onClicked: lit ? Talk.stopShowing() : share.shown = true }
                CallBtn {
                    enabled: w.talking; icon: "help"; lit: w.helping || w.help === "mine"; label: w.helping || w.help === "mine" ? "Stop help" : "Help"
                    onClicked: lit ? (w.help === "mine" ? Talk.stopShowing() : Talk.tell("help", { say: "stop" })) : more.show([
                        { name: "Help " + w.who + " on their laptop", icon: "help", off: w.help !== "", go: () => Talk.tell("help", { say: "ask" }) },
                        { name: "Let " + w.who + " use my laptop", icon: "laptop", off: w.help !== "", go: () => Talk.offer() }])
                }
                CallBtn { icon: "message"; label: "Messages"; onClicked: Shell.openWith("hub", "talk") }
                CallBtn { icon: "more"; label: "More"; onClicked: more.show([
                    { name: "Microphone and camera", icon: "gear", go: () => gear.shown = true },
                    { name: w.full ? "Leave full screen" : "Full screen", icon: "full", side: "F", go: () => w.flipFull() },
                    { name: "Keep it small", icon: "minus", go: () => w.put() }]) }
                CallBtn { icon: "hangup"; stop: true; label: w.talking ? "End" : "Cancel"; onClicked: Talk.tell("end") }
            }
        }
    }
    Pop { id: more; parent: keys }
    CallShare { id: share }
    Rectangle {
        id: gear
        property bool shown: false
        visible: shown; anchors.fill: parent; color: Qt.rgba(0, 0, 0, .55)
        MouseArea { anchors.fill: parent; hoverEnabled: true; onClicked: gear.shown = false; onWheel: {} }
        Glass { tint: Theme.solid; radius: 16; width: 380; height: g.implicitHeight + 44; anchors.centerIn: parent
            MouseArea { anchors.fill: parent }
            CallGear { id: g; x: 22; y: 22; width: parent.width - 44; on: gear.shown; Btn { label: "Done"; main: true; anchors.right: parent.right; onClicked: gear.shown = false } } }
    }
}
