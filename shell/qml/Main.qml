import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import BMC.System
import "catalog.js" as Catalog
import "phones.js" as Words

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

    Connections {
        target: Shared
        function show(path) { Shell.openWith("files", path.slice(0, path.lastIndexOf("/"))) }
        function name(path) { return path.split("/").pop() }
        function onClash(path, copy, by) {
            const mine = by === Shared.person
            Shell.notify("files", "Two versions of " + name(path), (mine ? "It changed on the shared drive while you had it open. " : by + " saved it at the same time. ") + "Both were kept: " + (mine ? "yours" : "theirs") + " is " + name(copy) + ".", [{ name: "Show", go: () => show(copy) }])
        }
        function onUnsaved(path) { Shell.notify("info", name(path) + " wasn’t saved", "The shared drive went away. Save it again, or save a copy on this laptop.") }
        function onProblem(message) { Shell.notify("info", "Shared drive", message) }
        function onBinned(why) { if (why) Shell.notify("info", "Shared drive", why); else Audio.play("trash") }
    }

    // Work that a closed lid must not cut off.
    readonly property bool recording: Capture.recording || Capture.finishing
    onRecordingChanged: Care.hold("record", recording ? "Recording the screen" : "")
    readonly property bool installing: Object.values(Toolbox.jobs).some(j => j.state === "working" || j.state === "removing")
    onInstallingChanged: Care.hold("install", installing ? "Installing an app" : "")
    readonly property bool copying: Shell.mover.busy
    onCopyingChanged: Care.hold("copy", copying ? "Copying files" : "")
    Connections {
        target: Care
        function onClosedAwake() { Shell.lock() }
        function onTight(id, memory) {
            const name = Shell.app(id)?.name ?? ""
            Shell.notify("info", "Memory is nearly full", name ? name + " uses the most of what you’re not looking at, " + Catalog.size(memory) + "." : "Close something you don’t need.",
                         name ? [{ name: "Close " + name, go: () => Programs.closeAll(id) }] : [])
        }
    }

    // A founder can lock or erase this laptop from BMC Hub. The root service does it; the desktop signs out and steps aside.
    Connections { target: Lost; function onChanged() { root.lost() } }
    Connections { target: Session; function onChanged() { root.enlist() } }
    Timer { interval: 600000; repeat: true; running: Shell.inside && Session.signedIn && !Lost.id; triggeredOnStart: true; onTriggered: root.enlist() }
    function enlist() { if (Shell.inside && !Lost.locked) Lost.join(Account.displayName, Sys.hardware.laptop ?? "") }
    function lost() { if (!Lost.locked) return; if (Session.signedIn) Session.signOut(); if (Shell.inside) Shell.lock() }

    // What Settings chose, carried out.
    Connections {
        target: Posts
        function onArrived(id, app, file, title, body, acts, urgent) {
            const it = Programs.installed.find(a => a.file === file || a.name === app)
            Shell.notify("bell", title || app, body, acts.map(a => ({ name: a.name, go: () => Posts.chosen(id, a.id) })), it?.name ?? app, urgent)
        }
    }
    Connections {
        target: Store
        function onWallsAdded(paths, problem) {
            if (paths.length && Shell.waiting) Shell.showWall(paths[0])
            if (problem) Shell.notify("picture", "Background", problem)
            Shell.waiting = false
        }
    }
    // Another screen was plugged in.
    Connections {
        target: Screens
        function use(name, how) {
            const m = Screens.list.find(x => x.main && x.name !== name) ?? Screens.list.find(x => x.name !== name)
            if (!m) return
            if (how === "mirror") Screens.mirror(name, m.name)
            else if (how === "only") { Screens.setMain(name); Screens.setOn(m.name, false) }
            else { Screens.mirror(name, ""); Screens.place(name, "right") }
        }
        function onArrived(name, title) {
            if (Pref.newScreen !== "ask") { use(name, Pref.newScreen); return }
            Shell.notify("desktop", title, "How do you want to use this screen?", [{ name: "More room", go: () => use(name, "extend") }, { name: "Same picture", go: () => use(name, "mirror") }, { name: "Only this one", go: () => use(name, "only") }], "", true)
        }
    }
    Timer { interval: 1800000; running: Shell.inside && Pref.spaceWarn; repeat: true; triggeredOnStart: true; onTriggered: Store.room() }
    Connections { target: Store; property bool told: false; function onLow(left) { if (!told) Shell.notify("disk", "Space is running low", left + " left. Settings can clean up.", [{ name: "Make room", go: () => Shell.open("settings", "storage") }]); told = true } }
    Connections { target: Tune; function onDaylight(day) { Shell.look = day ? "light" : "dark" } }
    Binding { target: Rest; property: "busy"; value: Shell.watching || (Pref.awakeBusy && (root.recording || Care.busy.length > 0)) }
    Connections {
        target: Rest
        function onDarken() { if (Shell.inside) Screens.off() }
        function onAct(what) { what === "lock" ? Shell.lock() : Shell.toggle("menu") }
    }
    Connections { target: Screens; function onFailed(why) { Shell.notify("desktop", "Display", why) } }
    Connections { target: Machine; function onFailed(why) { Shell.notify("info", "Settings", why) } }
    Binding { target: Audio; property: "level"; value: Pref.alertLevel / 100 }
    Binding { target: Audio; property: "clicks"; value: Pref.clickSounds }
    Binding { target: Audio; property: "top"; value: Pref.over100 ? 1.5 : 1 }
    // A different picture of your own each hour or each day.
    Timer {
        interval: 60000; repeat: true; running: Pref.wallTurn !== "off" && Shell.inside; triggeredOnStart: true
        property bool begun: false
        onTriggered: {
            const now = new Date(), mark = Pref.wallTurn === "hour" ? now.getHours() + 24 * now.getDate() : now.getDate(), was = Desk.load("turnedAt", -1)
            if (Pref.wallTurn === "start" ? !begun : was !== mark) { if (was !== -1 || Pref.wallTurn === "start") Shell.nextWall(); Desk.save("turnedAt", mark) }
            begun = true
        }
    }
    Window {
        id: blink
        visible: false; color: "transparent"; title: "Flash"; width: Screen.width; height: Screen.height
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        // Two slow, soft pulses. Quick flashing can hurt people with photosensitive epilepsy.
        Rectangle { id: sheet; anchors.fill: parent; color: "white"; opacity: 0 }
        SequentialAnimation { id: pulse; loops: 2; NumberAnimation { target: sheet; property: "opacity"; to: .4; duration: 260 } NumberAnimation { target: sheet; property: "opacity"; to: 0; duration: 420 } onFinished: blink.visible = false }
        Connections { target: Shell; function onFlash() { blink.visible = true; pulse.restart() } }
    }
    ScreenGuard {}
    PhoneAsk {}
    // Phones: who this laptop is to them, what they sent, and what a closed lid must wait for.
    readonly property var phoneMe: [Pref.phoneName || Account.displayName + "’s laptop", Desk.home + "/" + Pref.phoneFolder, Pref.phoneReceive && Shell.stage === "desk", !Shell.inside]
    onPhoneMeChanged: if (started) Phones.set(...phoneMe)
    readonly property string phoneBusy: Phones.moving ? "Sending files with a phone" : Phones.camera.phone ? "A phone is the camera" : ""
    onPhoneBusyChanged: Care.hold("phone", phoneBusy)
    Connections {
        target: Phones
        function onArrived(m) {
            const n = m.saved, one = m.paths.length === 1 ? m.paths[0] : ""
            Shell.notify("phone", n ? (n === 1 ? "A file" : n + " files") + " from " + m.who : m.who, m.state === "done" ? (one ? one.split("/").pop() + ", in " : "In ") + Pref.phoneFolder + "."
                : m.state === "stopped" ? "Stopped before everything was here." : m.failed + (m.failed === 1 ? " file" : " files") + " didn’t arrive. Ask them to send again.",
                !n ? [] : one ? [{ name: "Open", go: () => Shell.openFile(one, Files.kindAt(one)) }, { name: "Show in Files", go: () => Shell.reveal(one) }] : [{ name: "Show in Files", go: () => Shell.reveal(m.paths[0]) }])
            if (n) Audio.play("finished")
        }
        function onSent(m) {
            if (m.state === "stopped") return
            Shell.notify("phone", m.state === "done" ? "Sent to " + m.who : "Not sent" + (m.who ? " to " + m.who : ""), m.state === "done" ? (m.count === 1 ? "It’s on the phone." : m.count + " files are on the phone.") : Words.why(m))
        }
        function onMessage(who, text) {
            const link = /^https?:\/\/\S+$/.test(text.trim()) ? text.trim() : ""
            Shell.notify("phone", "From " + who, text.length > 300 ? text.slice(0, 300) + "…" : text, (link && Programs.has("brave") ? [{ name: "Open link", go: () => Programs.start("brave", [link]) }] : []).concat([{ name: "Copy", go: () => Phones.copy(text) }]), "", true)
        }
        function onFull(who, size) { Shell.notify("disk", "Not enough space", who + " wanted to send " + Catalog.size(size) + ". Make room, then ask them to send again.", [{ name: "Make room", go: () => Shell.open("settings", "storage") }]) }
    }

    readonly property bool guarded: !Shell.inside
    onGuardedChanged: if (started) Desk.guard(guarded)
    function begin() {
        Desk.guard(guarded)
        Sys.ready()
        Desk.titleBars(Shell.look)
        Desk.windowMotion(Theme.pace)
        Tune.start(); Rest.start(); Pref.index(Pages.all); Posts.start(); Store.sweepTrash()
        Mixer.start(Pref.mono, Pref.rate, Pref.buffer)
        if (Account.ready) Desk.lockOnStart(true)
        lost()
        Phones.set(...phoneMe)
        if (Shell.startSound && Shell.stage === "intro") sting.start()
    }
    // Sound needs a moment after the picture; try once it is there.
    Timer { id: sting; property int tries: 0; interval: 350; repeat: true; onTriggered: { tries++; Audio.refresh(); if (Audio.available || tries > 20) { stop(); Audio.play("startup") } } }

    Window {
        id: bar
        visible: Shell.inside; color: "transparent"; title: "Top bar"
        width: Screen.width - (flat ? 0 : 28); height: 46
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerTop
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        readonly property bool flat: Shell.filled || Pref.barShape === "full"
        readonly property int up: !flat && Pref.barShape === "floating" ? 8 : 0
        LayerShell.Window.margins.top: up
        LayerShell.Window.margins.left: flat ? 0 : 14
        LayerShell.Window.margins.right: flat ? 0 : 14
        LayerShell.Window.exclusionZone: 46
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        Bar { anchors.fill: parent }
    }

    Binding { target: Shell; property: "dockPlace"; value: dock.place }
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
        readonly property real slide: tuck && Shell.dockHides && Shell.pane !== "tour" && !peek && !face.dragging && !edge.containsDrag ? 1 : 0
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
            readonly property string says: face.carried && face.away && face.canLeave ? "Let go to remove" : Pref.dockTips ? face.pointed : ""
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
        LayerShell.Window.anchors: (Pref.noteCorner === "bottom" ? LayerShell.Window.AnchorBottom : LayerShell.Window.AnchorTop) | LayerShell.Window.AnchorRight
        LayerShell.Window.margins.top: 12
        LayerShell.Window.margins.bottom: 16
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
            Timer { id: away; interval: Pref.noteTime * (toast.acts.length ? 2300 : 1000); onTriggered: toast.open = false }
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
            else if (name === "hush") Alarms.stop()
            else if (name === "read-aloud") Pref.reader = Tune.hasReader && !Pref.reader
            else if (!Shell.inside) return
            else if (name === "power-key") Rest.press()
            else if (name === "controls") Shell.toggle("quick")
            else if (name === "spaces" || name === "clips") Shell.toggle(name)
            else if (name === "menu" || name === "power") Shell.toggle("menu")
            else if (name === "all-windows") Desk.overview()
            else if (name === "show-desktop") Programs.clearDesk()
            else if (name === "search") Shell.toggle("find")
            else if (name === "notifications") Shell.toggle("notes")
            else if (name === "shot-part") Shell.capture("part")
            else if (name === "shot-screen") Shell.capture("screen")
            else if (name === "record") Shell.capture("record")
            else if (name === "tasks") Shell.open("tasks")
            else if (name.startsWith("open-")) Shell.open(name.slice(5))
            else if (name.startsWith("settings/")) Shell.open("settings", name.slice(9))
            else if (name === "settings" || name === "files" || name === "terminal") Shell.open(name)
        }
    }
    Connections {
        target: Sys
        property bool warned: false
        function onBatteryChanged() {
            const low = Sys.hasBattery && !Sys.charging && Sys.battery <= Pref.lowAt
            if (low && !warned) { Shell.notify("plug", "Battery is low", Sys.battery + "% left. Plug the laptop in."); if (Pref.lowDo === "quiet") Sys.mode = "quiet" }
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
        id: asks
        target: Guard
        function onSaid(kind, title, body, more) {
            const see = { name: "See", go: () => Shell.open("settings", "security") }
            const acts = kind === "paused" ? [{ name: "Stop it", go: () => Guard.ask({ do: "end-paused" }) }, see] : [see]
            if (Shell.inside) Shell.notify("shield", title, body, acts)
        }
        // A network nobody has answered for yet. It counts as a stranger's until someone says so.
        property string offered
        function onChanged() {
            const n = Guard.network
            if (!Shell.inside || !n.id || n.id === offered || n.asked || n.home || n.open) return
            offer.restart()   // after the welcome and "Connected"
        }
    }
    Timer {
        id: offer
        interval: 9000; running: Shell.inside
        onTriggered: {
            const n = Guard.network
            if (!Shell.inside || !n.id || n.asked || n.home || n.open) return
            asks.offered = n.id
            Shell.notify("wifi", "Is " + n.name + " your home network?", "At home, other devices can find this laptop and send it files. Everywhere else it stays hidden.",
                [{ name: "Yes, home", go: () => Guard.setHome(true) }, { name: "No", go: () => Guard.setHome(false) }])
        }
    }
    Connections {
        target: Drives
        function onPluggedIn(id, name) {
            Audio.play("plugged")
            root.sticks[id] = name
            if (Pref.cameraCards) Drives.peek(id); else root.greetDrive(id)
        }
        function onPeeked(id, path) { if (path) Cards.look(id, path); else root.greetDrive(id) }
        function onUnplugged(name) { Audio.play("unplugged") }
        function onOpened(path) { if (!Shell.choosing) Shell.openFile(path, "folder") }
        function onEjected(name) { Shell.notify("usb", name, "You can take it out now.") }
        function onFailed(why) { Shell.notify("info", "USB drive", why) }
    }
    // A drive that isn't from a camera, or that nobody wants to copy.
    property var sticks: ({})
    function greetDrive(id) {
        if (Pref.usb === "open") Drives.open(id)
        else if (Pref.usb === "ask") Shell.notify("usb", sticks[id] ?? "USB drive", "What do you want to do with it?", [{ name: "Open in Files", go: () => Drives.open(id) }, { name: "Eject", go: () => Drives.eject(id) }, { name: "Nothing" }])
    }
    Connections {
        target: Cards
        function onFound(id, at, count, bytes) {
            if (!count) { root.greetDrive(id); return }
            const to = place => () => Cards.copy(id, at, place + "/Camera")
            Shell.notify("camera", root.sticks[id] ?? "Camera card", count + (count === 1 ? " photo or video, " : " photos and videos, ") + Catalog.size(bytes) + ". Copy them into a folder for each day?",
                [{ name: "Copy", go: to(Desk.home + "/Pictures") }, Shared.on ? { name: "Copy to BMC Shared", go: to(Shared.at) } : { name: "Open in Files", go: () => Drives.open(id) }, { name: "Not now" }], undefined, true)
        }
        function onFinished(id, copied, there, failed, into, stopped) {
            const said = [copied ? copied + (copied === 1 ? " file copied and checked" : " files copied and checked") : "", there ? there + " already here" : "", failed ? failed + " couldn’t be copied" : ""].filter(x => x).join(", ")
            Shell.notify(failed ? "info" : "camera", stopped ? "Copying stopped" : failed ? "Some files didn’t copy" : "Camera card copied", (said || "Nothing was copied") + ". The card itself wasn’t changed.",
                [{ name: "Show", go: () => Shell.openFile(into, "folder") }, { name: "Eject the card", go: () => Drives.eject(id) }], undefined, failed > 0)
        }
    }
    readonly property bool carding: Cards.busy
    onCardingChanged: Care.hold("card", carding ? "Copying a camera card" : "")
    Binding { target: Clips; property: "on"; value: Pref.clips && Shell.inside }
    Connections {
        target: Screens
        function onArrived(name, title) {
            if (!Shell.inside) return
            Shell.newScreen = { name: name, title: title }
            if (Pref.newScreen === "ask") Shell.pane = "screen"; else Shell.useScreen(Pref.newScreen)
        }
    }
    // Windows programs: one question before a new file runs, then news about it.
    Connections {
        target: Windows
        function onAsk(path, name) { trust.path = path; trust.name = name }
        function onStarted(name) { Shell.notify("grid", name, "Opening. The first time can take up to a minute.") }
        function onInstalled(ids, names) { Shell.notify("grid", names.length === 1 ? names[0] + " is installed" : names.length + " programs are installed", names.length === 1 ? "Find it with Search, or in the BMC+ Toolbox." : names.join(", ")) }
        function onFailed(name, why) { Shell.notify("info", name, why) }
    }
    Window {
        id: trust
        property string path
        property string name
        visible: path !== "" && Shell.inside; color: "transparent"; title: "Open a Windows program?"
        width: Screen.width; height: Screen.height
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityExclusive
        Ask {
            shown: trust.visible; title: "Open " + trust.name + "?"; yes: "Open"
            body: "Only open Windows programs from people or companies you trust. It can change files in your Desktop, Documents, Downloads, Music, Pictures and Videos, but not the rest of bmcOS. Not every Windows program works here."
                + (trust.visible && Sys.fromUsb ? "\n\n" + (Toolbox.place === "memory" ? "This USB stick can’t save, so anything you install is gone when you turn the laptop off. " : "") + "There is room for about " + Windows.room() + "." : "")
            onAnswered: ok => { const p = trust.path; trust.path = ""; if (ok) Windows.trust(p) }
        }
    }
    Snipping {}
    Ringing {}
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
            if (Shell.inside && !greeted) { greeted = true; for (const id of Pref.startApps) if (Shell.app(id)) Shell.open(id); Desk.lockAfter(Shell.lockAfter); if (Sys.fromUsb && !Laptop.kept) hello.start(); if (Laptop.kept) Laptop.ask("look") }
        }
    }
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
}
