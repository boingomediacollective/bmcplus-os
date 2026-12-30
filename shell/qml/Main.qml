import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import BMC.System

// The windows that make up the desktop, from the back to the front.
Parts {
    id: root
    property bool started: false

    // Background on every screen.
    Instantiator {
        model: Qt.application.screens
        Window {
            id: back
            required property var modelData
            required property int index
            screen: modelData
            width: modelData.width; height: modelData.height
            visible: true; color: "black"; title: "Background"
            LayerShell.Window.scope: "desktop"
            LayerShell.Window.layer: LayerShell.Window.LayerBackground
            LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
            LayerShell.Window.exclusionZone: -1
            LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityOnDemand
            Wall { anchors.fill: parent }
            Desktop { anchors.fill: parent; visible: back.index === 0 && Shell.inside }
            onFrameSwapped: if (!root.started) { root.started = true; root.begin() }
        }
    }

    readonly property bool guarded: !Shell.inside
    onGuardedChanged: if (started) Desk.guard(guarded)
    function begin() {
        Desk.guard(guarded)
        Sys.ready()
        Desk.titleBars(Shell.look)
        Desk.windowMotion(Theme.pace)
        if (Account.ready) Desk.lockOnStart(true)
        if (Shell.startSound && Shell.stage === "intro") sting.start()
    }
    // Sound needs a moment after the picture; try once it is there.
    Timer { id: sting; property int tries: 0; interval: 350; repeat: true; onTriggered: { tries++; Audio.refresh(); if (Audio.available || tries > 20) { stop(); Audio.play("startup") } } }

    Window {
        id: bar
        visible: Shell.inside; color: "transparent"; title: "Top bar"
        width: Screen.width - 28; height: 46
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerTop
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.margins.left: Shell.filled ? 0 : 14
        LayerShell.Window.margins.right: Shell.filled ? 0 : 14
        LayerShell.Window.exclusionZone: 46
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        Bar { anchors.fill: parent }
    }

    Window {
        id: dock
        // Out of the way whenever a window reaches into its place. The pointer at the edge brings it back.
        readonly property rect place: Shell.dockLeft ? Qt.rect(screen.virtualX, screen.virtualY + (Screen.height - face.height) / 2, face.width + 12, face.height)
                                                     : Qt.rect(screen.virtualX + (Screen.width - face.width) / 2, screen.virtualY + Screen.height - face.height - 12, face.width, face.height + 12)
        readonly property bool inTheWay: Shell.filled || (Programs.moves, Programs.covers(place))
        property bool tuck: false
        onInTheWayChanged: think.restart()
        Timer { id: think; interval: dock.inTheWay ? 60 : 220; onTriggered: dock.tuck = dock.inTheWay }
        property bool peek: false
        readonly property real slide: tuck && Shell.dockHides && !peek && !face.dragging && !edge.containsDrag ? 1 : 0
        property real gone: slide
        Behavior on gone { NumberAnimation { duration: Theme.slow; easing.type: Easing.OutCubic } }
        visible: Shell.inside; color: "transparent"; title: "Dock"
        // Room above the icons for the name and the lift.
        readonly property int extra: 56
        readonly property bool off: gone >= 1
        width: Shell.dockLeft ? (off ? 2 : face.width + 12 + 200) : off ? Screen.width : face.width + 180
        height: Shell.dockLeft ? (off ? Screen.height - 60 : face.height + 40) : (off ? 2 : face.height + 12 + extra)
        // Only the dock itself takes the pointer; what is under the empty room beside it stays clickable.
        readonly property rect solid: off ? Qt.rect(0, 0, width, height) : Shell.dockLeft ? Qt.rect(0, face.y, face.width + 14, face.height) : Qt.rect(face.x, height - face.height - 20, face.width, face.height + 20)
        onSolidChanged: Desk.reach(dock, solid)
        onVisibleChanged: Desk.reach(dock, solid)
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerTop
        LayerShell.Window.anchors: Shell.dockLeft ? LayerShell.Window.AnchorLeft : LayerShell.Window.AnchorBottom
        LayerShell.Window.exclusionZone: Shell.dockHides ? 0 : (Shell.dockLeft ? face.width : face.height) + 18
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        HoverHandler { id: over; onHoveredChanged: hovered ? (dock.peek = true) : leave.restart() }
        DropArea { id: edge; anchors.fill: parent; keys: ["text/uri-list"]; onEntered: e => e.accepted = true; onDropped: d => d.accept(Qt.IgnoreAction) }
        Timer { id: leave; interval: 450; onTriggered: if (!over.hovered) dock.peek = false }
        DockBar {
            id: face
            x: Shell.dockLeft ? 12 - (width + 14) * dock.gone : (dock.width - width) / 2
            y: Shell.dockLeft ? (dock.height - height) / 2 : dock.height - height - 12 + (height + 14) * dock.gone
        }
        Rectangle {
            readonly property string says: face.carried && face.away && face.canLeave ? "Let go to remove" : face.pointed
            visible: says !== "" && dock.gone < .1; radius: 8; color: Theme.solid; border.color: Theme.ring
            width: tip.implicitWidth + 22; height: 28
            readonly property real mid: face.pointedAt
            x: Shell.dockLeft ? face.x + face.width + 14 : Math.max(2, Math.min(dock.width - width - 2, face.x + mid - width / 2))
            y: Shell.dockLeft ? face.y + mid - height / 2 : face.y - height - 14
            T { id: tip; text: parent.says; font.pixelSize: 13; font.weight: Font.Medium; anchors.centerIn: parent }
        }
    }

    Window {
        id: over_
        visible: Shell.inside && Shell.pane !== ""; color: "transparent"; title: "Panel"
        width: Screen.width; height: Screen.height
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityExclusive
        Panes { anchors.fill: parent }
    }

    Window {
        id: pop
        visible: Shell.inside && toast.open; color: "transparent"; title: "Notification"
        width: 344; height: toast.height + 4
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorRight
        LayerShell.Window.margins.top: 12
        LayerShell.Window.margins.right: 0
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        Glass {
            id: toast
            property bool open: false
            property var acts: []
            width: 330; height: note.height + (acts.length ? 46 : 0); radius: 14; tint: Theme.panel; live: true
            Notice { id: note; width: parent.width; onClicked: toast.open = false }
            Row {
                x: 56; y: note.height + 4; spacing: 8
                Repeater { model: toast.acts; Btn { required property var modelData; required property int index; main: index === 0; label: modelData.name; onClicked: { toast.open = false; modelData.go?.() } } }
            }
            Timer { id: away; interval: toast.acts.length ? 14000 : 5500; onTriggered: toast.open = false }
            Connections { target: Shell; function onToast(icon, title, body, acts) { toast.acts = acts; note.icon = icon; note.title = title; note.body = body; toast.open = true; away.restart() } }
        }
    }

    // Setup covers everything and holds the keyboard.
    Window {
        id: cover
        visible: !Shell.inside || curtain.opacity > 0; color: "transparent"; title: "bmcOS"
        width: Screen.width; height: Screen.height
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: Shell.inside ? LayerShell.Window.KeyboardInteractivityNone : LayerShell.Window.KeyboardInteractivityExclusive
        Item {
            id: curtain
            anchors.fill: parent; opacity: Shell.inside ? 0 : 1
            Behavior on opacity { enabled: Shell.inside; NumberAnimation { duration: Theme.slow } }
            Loader { anchors.fill: parent; focus: true; active: cover.visible; sourceComponent: Shell.stage === "laptop" ? laptopFace : setupFace }
        }
    }

    Component { id: setupFace; Setup {} }
    Component { id: laptopFace; LaptopCare {} }

    Instantiator {
        model: Shell.openApps
        AppWindow { required property var model; appId: model.appId; file: model.file; key: model.key }
    }

    Connections {
        target: Desk
        function onIdle() { if (!Capture.recording && !Shell.watching) Shell.lock() }
        function onAction(name) {
            if (name === "volume-up") Audio.volume = Audio.volume + .05
            else if (name === "volume-down") Audio.volume = Audio.volume - .05
            else if (name === "mute") Audio.muted = !Audio.muted
            else if (name === "brighter") Sys.brightness = Sys.brightness + .08
            else if (name === "dimmer") Sys.brightness = Sys.brightness - .08
            else if (name === "play") Playing.toggle()
            else if (name === "next-song") Playing.next()
            else if (name === "last-song") Playing.previous()
            else if (!Shell.inside) return
            else if (name === "controls") Shell.toggle("quick")
            else if (name === "menu" || name === "power") Shell.toggle("menu")
            else if (name === "all-windows") Desk.overview()
            else if (name === "show-desktop") Programs.clearDesk()
            else if (name === "search") Shell.toggle("find")
            else if (name === "notifications") Shell.toggle("notes")
            else if (name === "shot-part") Shell.capture("part")
            else if (name === "shot-screen") Shell.capture("screen")
            else if (name === "record") Shell.capture("record")
            else if (name === "settings" || name === "files" || name === "terminal") Shell.open(name)
        }
    }
    Connections {
        target: Sys
        property bool warned: false
        function onBatteryChanged() {
            const low = Sys.hasBattery && !Sys.charging && Sys.battery <= 15
            if (low && !warned) Shell.notify("plug", "Battery is low", Sys.battery + "% left. Plug the laptop in.")
            warned = low
        }
    }
    Binding { target: Audio; property: "effects"; value: Shell.sounds && !Capture.recording }   // quiet while recording
    Connections {
        target: Capture
        function onSaved(path, video) {
            if (!video) Audio.play("screenshot")
            Shell.notify(video ? "record" : "picture", video ? "Recording saved" : "Screenshot saved", video ? "It’s in Videos, Recordings." : "Copied, and kept in Pictures, Screenshots.",
                [{ name: "Open", go: () => Shell.openFile(path, video ? "video" : "picture") }, { name: "Show in Files", go: () => Shell.openFile(path.slice(0, path.lastIndexOf("/")), "folder") }])
        }
        function onFailed(why) { Shell.notify("info", "Capture", why) }
    }
    Connections {
        target: Drives
        function onPluggedIn(id, name) {
            Audio.play("plugged")
            Shell.notify("usb", name, "What do you want to do with it?", [{ name: "Open in Files", go: () => Drives.open(id) }, { name: "Eject", go: () => Drives.eject(id) }, { name: "Nothing" }])
        }
        function onUnplugged(name) { Audio.play("unplugged") }
        function onOpened(path) { Shell.openFile(path, "folder") }
        function onEjected(name) { Shell.notify("usb", name, "You can take it out now.") }
        function onFailed(why) { Shell.notify("info", "USB drive", why) }
    }
    Snipping {}
    Connections {
        target: Net
        property string last
        function onChanged() { if (Net.current && Net.current !== last && Shell.inside) Shell.notify("wifi", "Connected", Net.current); last = Net.current }
    }
    Connections {
        target: Shell
        property bool greeted: false
        function onStageChanged() { greet() }
        Component.onCompleted: greet()
        function greet() {
            if (Shell.inside && !greeted) { greeted = true; Desk.lockAfter(Shell.lockAfter); if (Sys.fromUsb && !Laptop.kept) hello.start(); if (Laptop.kept) Laptop.ask("look") }
        }
    }
<<<<<<< HEAD
    // What happened while this laptop was starting.
    Connections {
        target: Laptop
        property bool told: false
        function onAnswered(name, r) {
            if (name !== "look" || told || !Laptop.kept) return
            told = true
            if (r.fell_back) Shell.notify("restart", "Back on the previous version", "The new version didn’t start twice, so bmcOS " + r.version + " is running. Your files are all here.")
            if (r.by_code) Shell.notify("lock", "You used your recovery code", "Pick a new password now.", [{ name: "Change it", go: () => Shell.open("settings", "laptop") }])
        }
    }
    // New versions: looks now and then, says so once, and never restarts by itself.
    Timer { interval: 120000; running: Laptop.kept && Shell.inside; repeat: true; onTriggered: { interval = 6 * 3600000; Laptop.ask("news_check"); newsLater.start() } }
    Timer { id: newsLater; interval: 45000; onTriggered: Laptop.ask("news") }
    Connections {
        id: news
        target: Laptop
        property string told
        property bool getting: false
        function onAnswered(name, r) {
            if (!name.startsWith("news") || r.problem) return
            if (r.job.running) { getting = true; newsWatch.start(); return }
            if (getting) {
                getting = false
                if (r.job.got) Shell.notify("restart", "bmcOS " + r.job.got + " is ready", "It takes over when you restart. Until then nothing changes.", [{ name: "Restart now", go: () => Sys.restart() }, { name: "Later" }])
                else if (r.job.problem) Shell.notify("info", "The update stopped", r.job.problem, [{ name: "Open Updates", go: () => Shell.open("settings", "updates") }])
            } else if (r.new && !r.new.failed && !r.staged && told !== r.new.version) {
                told = r.new.version
                if (Shell.readingNews) return
                Shell.notify("restart", "bmcOS " + r.new.version + " is out", r.new.notes.split("\n").slice(0, 3).join("\n"), [{ name: "Download", go: () => Laptop.ask("news_get") }, { name: "What’s new", go: () => Shell.open("settings", "updates") }])
            }
        }
    }
    Timer { id: newsWatch; interval: 5000; onTriggered: Laptop.ask("news") }
    Timer { id: hello; interval: 1600; onTriggered: Shell.notify("usb", "Running from your USB", "This is a fresh start: nothing is saved, and your laptop’s own drive isn’t touched.") }
=======
    Timer { id: hello; interval: 1600; onTriggered: Shell.notify("usb", "Running from your USB", (Sys.keeps ? "What you save stays on this USB." : "Try anything. Nothing is saved.") + " Your laptop’s own drive isn’t touched.") }
>>>>>>> origin/claude/project-thread-tibw8w
}
