pragma Singleton
import QtQuick
import BMC.System

// What is on screen right now, and every choice Malakai can change.
QtObject {
    id: shell

    // Setup: intro, check, signin, user, pin, look, dock, ready. Then desk. The lock screen is a program of its own.
    property string stage: Account.ready ? "desk" : "intro"
    readonly property bool inside: stage === "desk"
    property string pane: ""          // menu, power, find, widgets, notes, wifi or nothing
    property string ownFront: "bmcOS"
    readonly property string frontName: Programs.front ? (app(Programs.front)?.name ?? Programs.front) : ownFront
    property bool ownFilled: false
    readonly property bool filled: ownFilled || Programs.filled   // a window fills the screen, so the dock hides

    property string look: Desk.load("look", "dark")
    property string effects: Desk.load("effects", Sys.lightPicked ? "light" : "full")
    property string wall: Desk.load("wall", "dark")
    property string highlight: Desk.load("highlight", "blue")
    property bool moving: Desk.load("moving", true)
    property bool dockLeft: Desk.load("dockLeft", false)
    property int dockSize: Desk.load("dockSize", 100)
    property bool dockHides: Desk.load("dockHides", true)
    property bool clock24: Desk.load("clock24", false)
    property int lockAfter: Desk.load("lockAfter", 10)
    property bool sounds: Desk.load("sounds", true)
    property bool startSound: Desk.load("startSound", true)
    property bool quietTime: false
    property bool watching: false     // a video is playing, so nothing locks
    property bool recSound: Desk.load("recSound", true)
    property string recMic: Desk.load("recMic", "default")
    onRecSoundChanged: Desk.save("recSound", recSound)
    onRecMicChanged: Desk.save("recMic", recMic)
    property var widgets: Desk.load("widgets", ["perf", "export", "cal"])
    property var spots: ({})
    property string note: Desk.load("note", "")

    onLookChanged: { Desk.save("look", look); Desk.titleBars(look) }
    onEffectsChanged: Desk.save("effects", effects)
    onWallChanged: Desk.save("wall", wall)
    onHighlightChanged: Desk.save("highlight", highlight)
    onMovingChanged: Desk.save("moving", moving)
    onDockLeftChanged: Desk.save("dockLeft", dockLeft)
    onDockSizeChanged: Desk.save("dockSize", dockSize)
    onDockHidesChanged: Desk.save("dockHides", dockHides)
    onClock24Changed: Desk.save("clock24", clock24)
    onLockAfterChanged: { Desk.save("lockAfter", lockAfter); Desk.lockAfter(lockAfter) }
    onSoundsChanged: Desk.save("sounds", sounds)
    onStartSoundChanged: Desk.save("startSound", startSound)
    onWidgetsChanged: Desk.save("widgets", widgets)
    onNoteChanged: Desk.save("note", note)

    readonly property var walls: [
        { id: "dark", name: "Sapphire" }, { id: "crystal", name: "Platinum" }, { id: "black", name: "Black tie" },
        { id: "mid", name: "Blue neon" }, { id: "ice", name: "Ice" }]

    // `page` is the app's own file, such as "HubApp.qml", and `size` its window: [width, height, least width].
    // `later` says plainly what a not-yet-built app will do and when it comes.
    readonly property var ownApps: [
        { id: "hub", name: "BMC Hub", group: 0, later: "Runs bmcplus.tv from your desktop: uploads, lives, scripts and shows.", when: "Arrives in stage 4" },
        { id: "files", name: "Files", group: 0 },
        { id: "toolbox", name: "BMC+ Toolbox", group: 0, later: "Installs apps and controls power and motion.", when: "Arrives in stage 5" },
        { id: "settings", name: "Settings", group: 0 },
        { id: "brave", name: "Brave", group: 1, later: "Your web browser. It isn’t in this version.", when: "Arrives in the next version" },
        { id: "obs", name: "OBS Studio", group: 1, later: "Records and goes live, linked to BMC Hub.", when: "Arrives with stage 4" },
        { id: "photoshop", name: "Photoshop", group: 1, later: "Open your Photoshop 2023 installer from Files. It hasn’t been tested on bmcOS yet, and Adobe asks for at least 8 GB of memory.", when: "Not installed" },
        { id: "res", name: "DaVinci Resolve", group: 1, hint: "Stronger laptops", later: "Resolve asks for 32 GB of memory and a separate graphics chip.", when: "Comes with a stronger laptop" },
        { id: "text", name: "Text Editor", group: 2 }, { id: "photos", name: "Photos", group: 2 }, { id: "player", name: "Player", group: 2 },
        { id: "calc", name: "Calculator", group: 2 }, { id: "recorder", name: "Recorder", group: 2 }, { id: "terminal", name: "Terminal", group: 2, later: "The command line.", when: "It isn’t in this version" },
        { id: "shared", name: "BMC Shared", group: 3, later: "The folder you both share, on the drive at home.", when: "Arrives in stage 3" },
        { id: "trash", name: "Trash", group: 9 }]
    // Apps people add keep their own icon. One that already has a place, like Photoshop, takes it.
    readonly property var apps: ownApps.filter(a => a.group < 2)
        .concat(Programs.installed.filter(a => !ownApps.some(o => o.id === a.id)).map(a => ({ id: a.id, name: a.name, group: 1, icon: a.icon })))
        .concat(ownApps.filter(a => a.group > 1))
    property Connections arrivals: Connections {
        target: Programs
        function onArrived(id, name) { if (!shell.docked.includes(id)) shell.docked = shell.docked.concat([id]) }
    }
    property var docked: Desk.load("docked", ["hub", "files", "toolbox", "settings", "brave", "obs", "photoshop", "shared"])
    onDockedChanged: Desk.save("docked", docked)

    // Files and folders kept in the dock.
    property var pins: Desk.load("pins", [])
    onPinsChanged: Desk.save("pins", pins)
    function unpin(path) { pins = pins.filter(p => p !== path) }
    function pin(paths) {
        const fresh = paths.filter(p => !pins.includes(p))
        if (!fresh.length) return
        pins = pins.concat(fresh)
        notify("files", "Kept in the dock", fresh.length === 1 ? fresh[0].split("/").pop() : fresh.length + " items", [{ name: "Undo", go: () => pins = pins.filter(p => !fresh.includes(p)) }])
    }
    function openPin(path) {
        const kind = Files.kindAt(path)
        if (kind) { openFile(path, kind); return }
        unpin(path); notify("info", path.split("/").pop(), "It isn’t there anymore, so it left the dock.")
    }
    // Everything that is dropped goes through one mover, so closing a window never stops it halfway.
    property Browser mover: Browser { onProblemChanged: if (problem) shell.notify("info", "Files", problem) }
    function land(files, to, ours) { mover.bring(files, to, Desk.ctrl(), ours) }
    function bin(paths) {
        const done = paths.filter(p => Files.moveToTrash(p)).length
        if (done) Audio.play("trash")
        if (done < paths.length) notify("info", "Files", "Something couldn’t be moved to the trash.")
    }

    property ListModel openApps: ListModel {}
    property ListModel notices: ListModel {}
    property bool unseen: false
    property string settingsPage: "look"

    signal raise(string id, string file)
    signal toast(string icon, string title, string body, var acts)   // acts: [{name, go}]

    function app(id) { return apps.find(a => a.id === id) }
    function isOpen(id) { return find(id) >= 0 || Programs.open[id] > 0 }
    function find(id) { for (let i = 0; i < openApps.count; i++) if (openApps.get(i).appId === id) return i; return -1 }
    function open(id, page) {
        if (!app(id)) return
        pane = ""
        if (id === "recorder") { pane = "record"; return }
        if (Programs.has(id)) { Programs.show(id); return }
        if (page) settingsPage = page
        openWith(id, "")
    }
    // Each app has one window; the text editor gets one for every file.
    property int made: 0
    function openWith(id, file) {
        if (find(id) >= 0 && !(id === "text" && file)) raise(id, file)
        else openApps.append({ appId: id, file: file, key: ++made })
    }
    function openFile(path, kind) {
        pane = ""
        if (kind === "folder") openWith("files", path)
        else if (kind === "picture") openWith("photos", path)
        else if (kind === "video" || kind === "sound") openWith("player", path)
        else if (kind === "text") openWith("text", path)
        else if (kind === "pdf" && Programs.has("brave")) Programs.start("brave", [Desk.fileUrl(path)])
        else if (kind === "program") Windows.run(path)
        else notify("info", path.split("/").pop(), kind === "zip" ? "Opening ZIP files comes with the full Files stage." : "No app here opens this kind of file yet.")
    }
    function closed(key) { for (let i = 0; i < openApps.count; i++) if (openApps.get(i).key === key) { openApps.remove(i); return } }
    function toggle(name) { if (inside) pane = pane === name ? "" : name }
    function flip(list, id) { return list.includes(id) ? list.filter(x => x !== id) : list.concat([id]) }

    function notify(icon, title, body, acts) {
        notices.insert(0, { icon: icon, title: title, body: body, at: Date.now() })
        while (notices.count > 30) notices.remove(30)
        if (pane !== "notes") unseen = true
        if (!quietTime) { Audio.play("notify"); toast(icon, title, body, acts ?? []) }
    }
    function lock() { if (inside) { pane = ""; Desk.lock() } }
    function enter() { stage = "desk"; Audio.play("click") }
    function signIn() { if (inside) pane = "signin" }   // the shared BMC+ sign-in, over whatever is open
    // Panels get out of the picture first.
    property int recordScreen: 0
    property string wanted
    property Timer shutter: Timer {
        interval: 260
        onTriggered: {
            if (shell.wanted === "record") Capture.record(shell.recordScreen, shell.recSound, shell.recMic)
            else Capture.screen(shell.wanted === "part")
        }
    }
    function capture(what) {
        const wait = pane !== ""
        pane = ""
        if (what === "record" && Capture.recording) { Capture.stopRecording(); return }
        wanted = what
        shutter.interval = wait || what === "record" ? 260 : 1
        shutter.restart()
    }
    function skipSetup() { Account.startTrial(); Desk.lockOnStart(true); enter() }
}
