pragma Singleton
import QtQuick
import BMC.System

// What is on screen right now, and every choice Malakai can change.
QtObject {
    id: shell

    // Setup: intro, check, signin, user, pin, look, dock, ready. Then desk or lock.
    property string stage: Account.resume() ? "lock" : "intro"
    readonly property bool inside: stage === "desk"
    property string pane: ""          // menu, power, find, widgets, notes, wifi or nothing
    property string frontName: "BMC+ OS"
    property bool filled: false       // a window fills the screen, so the dock hides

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
    onSoundsChanged: { Desk.save("sounds", sounds); Audio.effects = sounds }
    onStartSoundChanged: Desk.save("startSound", startSound)
    onWidgetsChanged: Desk.save("widgets", widgets)
    onNoteChanged: Desk.save("note", note)

    readonly property var walls: [
        { id: "dark", name: "Sapphire" }, { id: "crystal", name: "Platinum" }, { id: "black", name: "Black tie" },
        { id: "mid", name: "Blue neon" }, { id: "ice", name: "Ice" }]

    // `later` says plainly what a not-yet-built app will do and when it comes.
    readonly property var apps: [
        { id: "hub", name: "BMC Hub", group: 0, later: "Runs bmcplus.tv from your desktop: uploads, lives, scripts and shows.", when: "Arrives in stage 4" },
        { id: "files", name: "Files", group: 0, later: "Your files and the shared drive, with fast search and password ZIPs.", when: "Arrives in stage 3" },
        { id: "toolbox", name: "BMC+ Toolbox", group: 0, later: "Installs apps and controls power and motion.", when: "Arrives in stage 5" },
        { id: "settings", name: "Settings", group: 0 },
        { id: "brave", name: "Brave", group: 1, later: "Your web browser. It isn’t on the test USB yet.", when: "Arrives with stage 2" },
        { id: "obs", name: "OBS Studio", group: 1, later: "Records and goes live, linked to BMC Hub.", when: "Arrives with stage 4" },
        { id: "photoshop", name: "Photoshop", group: 1, later: "Your Photoshop 2023 gets tested first when Windows apps start working.", when: "Tested in stage 2" },
        { id: "res", name: "DaVinci Resolve", group: 1, hint: "Needs a stronger laptop", later: "Resolve asks for 32 GB of memory and a separate graphics chip.", when: "Comes with a stronger laptop" },
        { id: "shared", name: "BMC Shared", group: 2, later: "The folder you both share, on the drive at home.", when: "Arrives in stage 3" },
        { id: "trash", name: "Trash", group: 9 }]
    property var docked: Desk.load("docked", ["hub", "files", "toolbox", "settings", "brave", "obs", "photoshop", "shared"])
    onDockedChanged: Desk.save("docked", docked)

    property ListModel openApps: ListModel {}
    property ListModel notices: ListModel {}
    property bool unseen: false
    property string settingsPage: "look"

    signal raise(string id)
    signal toast(string icon, string title, string body)

    function app(id) { return apps.find(a => a.id === id) }
    function isOpen(id) { for (let i = 0; i < openApps.count; i++) if (openApps.get(i).appId === id) return true; return false }
    function open(id, page) {
        if (!app(id)) return
        pane = ""
        if (page) settingsPage = page
        if (isOpen(id)) raise(id)
        else openApps.append({ appId: id })
    }
    function closed(id) { for (let i = 0; i < openApps.count; i++) if (openApps.get(i).appId === id) { openApps.remove(i); return } }
    function toggle(name) { if (inside) pane = pane === name ? "" : name }
    function flip(list, id) { return list.includes(id) ? list.filter(x => x !== id) : list.concat([id]) }

    function notify(icon, title, body) {
        notices.insert(0, { icon: icon, title: title, body: body, at: Date.now() })
        while (notices.count > 30) notices.remove(30)
        if (pane !== "notes") unseen = true
        if (!quietTime) { Audio.play("notify"); toast(icon, title, body) }
    }
    function lock() { if (inside) { pane = ""; Audio.play("click"); stage = "lock" } }
    function enter() { Account.remember(); stage = "desk"; Audio.play("click") }
    function skipSetup() { Account.useTestAccount(); enter() }
}
