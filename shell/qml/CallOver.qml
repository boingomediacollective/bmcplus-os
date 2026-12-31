import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import BMC.System
import "talk.js" as Say
// Calls and messages wherever the founder is: someone calling, the strip that stays on top during a call,
// and pop-ups for new messages.
Parts {
    id: o
    readonly property var c: Talk.call
    readonly property bool ringing: c.stage === "ringing"
    readonly property bool inCall: c.stage === "talking" || c.stage === "calling"
    readonly property string who: Say.first(Talk.other.name)
    readonly property bool given: c.help === "mine"
    readonly property bool showing: Talk.sharing !== ""
    property bool small: false
    onInCallChanged: { small = false; Care.hold("call", inCall ? "In a call" : "") }
    Binding { target: Shell; property: "calling"; value: o.inCall }
    // The program starts with what was chosen last.
    Connections {
        target: Talk
        function onRunningChanged() { if (Talk.running) { const g = Desk.load("callGear", null); if (g) Talk.tell("choose", { mic: g.mic ?? "", speaker: g.speaker ?? "", camera: g.camera ?? "" }) } }
        function onCallWanted() { o.small = false; Qt.callLater(() => { const w = call.object; if (w) { w.show(); w.raise(); w.requestActivate() } }) }
        function onSaid(item) { if (!Talk.looking) Shell.notify("message", Talk.other.name ?? "", Say.brief(item), [{ name: "Open", go: () => Shell.openWith("hub", "talk") }], "Messages") }
        function onOver(why, mine, talked) {
            const says = Say.ended(why, mine, talked, Talk.other.name)
            if (says) Shell.notify("phone-call", "Call", says)
            else if (!mine && !talked && why === "missed") Shell.notify("phone-call", "Missed call", Talk.other.name ?? "", Talk.other.on ? [{ name: "Call back", go: () => Talk.tell("ring", { video: false }) }] : [], "Messages")
        }
        function onOops(why) { if (!o.inCall) Talk.looking ? HubData.said(why, true, null) : Shell.notify("message", "Messages", why) }
        function onLinked(name) { Shell.notify("check", "Your laptops are joined", "You can write to and call " + name + ".") }
        function onRemoved(name) { Shell.notify("message", "Messages", Say.first(name) + " unlinked the two laptops. Join them again to write or call.") }
    }

    Instantiator { id: call; active: o.inCall; CallWindow { small: o.small; onPut: o.small = true } }

    // ---- Someone is calling ----
    Timer { interval: 4200; repeat: true; triggeredOnStart: true; running: o.ringing && Shell.inside && !Shell.quietNow; onTriggered: Audio.play("ring") }
    Window {
        id: ring
        visible: o.ringing && Shell.inside; color: "transparent"; title: "Incoming call"; width: 400; height: card.height + 4
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop
        LayerShell.Window.margins.top: 18
        LayerShell.Window.exclusionZone: 0
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityOnDemand
        Glass {
            id: card
            width: parent.width; height: 158; radius: 18; tint: Theme.panel; live: true
            Accessible.role: Accessible.AlertMessage; Accessible.name: title.text + ". " + about.text
            Item {
                x: 22; y: 22; width: 56; height: 56
                Rectangle { id: wave; anchors.centerIn: parent; width: 56; height: width; radius: width / 2; color: "transparent"; border.color: Theme.main; border.width: 2; opacity: 0
                    SequentialAnimation { running: ring.visible && Theme.quick > 0; loops: Animation.Infinite
                        ParallelAnimation { NumberAnimation { target: wave; property: "width"; from: 56; to: 84; duration: 1400; easing.type: Easing.OutCubic } NumberAnimation { target: wave; property: "opacity"; from: .8; to: 0; duration: 1400 } }
                        PauseAnimation { duration: 1400 } } }
                TalkFace { size: 56; name: Talk.other.name ?? "" }
            }
            Column { x: 98; y: 28; width: parent.width - 116; spacing: 3
                T { id: title; text: Talk.other.name ?? ""; font.pixelSize: 19; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
                T { id: about; text: o.c.asksHelp ? "Is calling to ask for your help" : o.c.video ? "Is calling with video" : "Is calling"; quiet: true; font.pixelSize: 15 } }
            Row {
                spacing: 8; anchors { right: parent.right; rightMargin: 18; bottom: parent.bottom; bottomMargin: 16 }
                Btn { height: 38; label: "Not now"; onClicked: Talk.tell("end") }
                Btn { height: 38; visible: !!o.c.video; label: "Without camera"; onClicked: Talk.tell("take", { video: false }) }
                Btn { height: 38; label: "Answer"; icon: o.c.video ? "video" : "phone-call"; main: true; onClicked: Talk.tell("take", { video: !!o.c.video }) }
            }
        }
    }

    // ---- The strip on top ----
    Window {
        id: strip
        readonly property bool away: call.object?.visibility === Window.Minimized
        visible: o.inCall && Shell.inside && (o.small || o.showing || o.given || away); color: "transparent"; title: "Call"; width: line.implicitWidth + 28; height: 48
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop
        LayerShell.Window.margins.top: 54
        LayerShell.Window.exclusionZone: 0
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        Rectangle { anchors.fill: parent; radius: 14; color: o.given ? "#2b1016" : "#10141f"; border.width: o.given ? 2 : 1; border.color: o.given ? "#ff7484" : Qt.rgba(1, 1, 1, .2) }
        Row {
            id: line
            x: 14; spacing: 8; anchors.verticalCenter: parent.verticalCenter
            Rectangle { visible: o.showing; width: 9; height: 9; radius: 5; color: "#ff5d6c"; anchors.verticalCenter: parent.verticalCenter }
            T { anchors.verticalCenter: parent.verticalCenter; color: "#f1f4f9"; font.weight: Font.DemiBold; elide: Text.ElideRight; width: Math.min(implicitWidth, 330)
                text: o.given ? o.who + " is using your laptop" : o.showing ? o.who + " sees " + (Talk.sharing.length > 26 ? Talk.sharing.slice(0, 25) + "…" : Talk.sharing) : o.c.stage === "calling" ? "Calling " + o.who + "…" : Talk.other.name ?? "" }
            T { visible: o.c.stage === "talking" && !o.showing; color: "#c3cbd8"; anchors.verticalCenter: parent.verticalCenter; text: call.object ? Say.span(Math.max(0, (call.object.now - o.c.since) / 1000)) : "" }
            Item { width: 2; height: 1 }
            CallBtn { bare: true; size: 34; icon: on ? "mic" : "mic-off"; on: !!o.c.me?.mic; label: on ? "Mute" : "Unmute"; onClicked: Talk.tell("mic", { on: !on }) }
            CallBtn { bare: true; size: 34; icon: "window"; label: "Open the call"; onClicked: Talk.showCall() }
            CallWord { visible: o.showing || o.given; stop: true; label: o.given ? "Stop help" : "Stop sharing"; onClicked: Talk.stopShowing() }
            CallBtn { visible: !o.given && !o.showing; bare: true; size: 34; icon: "hangup"; stop: true; label: "End the call"; onClicked: Talk.tell("end") }
        }
    }
}
