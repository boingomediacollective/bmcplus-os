pragma Singleton
import QtQuick
import BMC.System

// What is on screen right now, and every choice Malakai can change.
QtObject {
    id: shell

    // Setup: intro, check, signin, user, pin, look, dock, ready. Then desk. The lock screen is a program of its own.
    property bool choosing: false              // a file chooser is open, and shows a drive itself
    // "laptop" is the installer or the recovery screen; from there nothing else can be reached.
    property string stage: Laptop.mode === "install" || Laptop.mode === "recovery" || Laptop.mode === "stick" && !Laptop.kept && !Laptop.fresh ? "laptop" : Account.ready ? "desk" : "intro"
    property bool readingNews: false      // the Updates page is open, so it needs no pop-up
    property bool saveAsked: false        // the "save on this USB" step was opened from Settings
    readonly property bool inside: stage === "desk"
    property string pane: ""          // menu, power, find, widgets, notes, wifi or nothing
    property string ownFront: "bmcOS"
    readonly property string frontName: Programs.front ? (app(Programs.front)?.name ?? Programs.front) : ownFront
    property bool ownFilled: false
    readonly property bool filled: ownFilled || Programs.filled   // a window fills the screen, so the dock hides

    property string look: Desk.load("look", "dark")
    property string effects: Desk.load("effects", Sys.lightPicked ? "light" : "full")
    property string wall: { const w = Desk.load("wall", "dark"); return ["black", "mid"].includes(w) ? "dark" : w }   // two older ones are gone
    property string highlight: Desk.load("highlight", "blue")
    property bool moving: Desk.load("moving", true)
    property string motion: Desk.load("motion", "")           // off, quick or smooth; nothing follows the look
    property bool dockGrows: Desk.load("dockGrows", true)
    property bool gaming: Desk.load("gaming", false)          // game launchers show up in the Toolbox
    property string toolboxPage: "get"
    readonly property var powerWords: ({ auto: "Quick when plugged in, and easier on the battery when not.", edit: "Quicker response while you work.", render: "Full speed until you change it back.", live: "Full speed, with the background held still.", quiet: "Cooler, quieter and easier on the battery." })
    onMotionChanged: { Desk.save("motion", motion); Desk.windowMotion(Theme.pace) }
    onDockGrowsChanged: Desk.save("dockGrows", dockGrows)
    onGamingChanged: Desk.save("gaming", gaming)
    property bool dockLeft: Desk.load("dockLeft", false)
    property int dockSize: Desk.load("dockSize", 100)
    property bool dockHides: Desk.load("dockHides", true)
    property bool clock24: Desk.load("clock24", false)
    property int lockAfter: Desk.load("lockAfter", 10)
    property bool sounds: Desk.load("sounds", true)
    property bool startSound: Desk.load("startSound", true)
    property bool quietTime: false
    property bool watching: false     // a video is playing, so nothing locks
    property bool calling: false      // in a call, so nothing locks either
    property bool recSound: Desk.load("recSound", true)
    property string recMic: Desk.load("recMic", "default")
    onRecSoundChanged: Desk.save("recSound", recSound)
    onRecMicChanged: Desk.save("recMic", recMic)
    // The capture chooser remembers how it was left.
    property bool snipVideo: false
    property string snipShape: Desk.load("snipShape", "area")
    property int snipWait: 0          // seconds before a picture
    property int snipCount: Desk.load("snipCount", 3)
    property bool snipping: false     // counting down
    onSnipShapeChanged: Desk.save("snipShape", snipShape)
    onSnipCountChanged: Desk.save("snipCount", snipCount)
    signal unsnip()
    property var widgets: Desk.load("widgets", ["perf", "export", "cal"])
    property var spots: ({})
    property string note: Desk.load("note", "")

    onLookChanged: { Desk.save("look", look); Desk.titleBars(look); suitWall() }
    // Light and dark each have their backgrounds. One of the founder's own, or a plain color, stays.
    property string darkWall: Desk.load("darkWall", "dark")
    onDarkWallChanged: Desk.save("darkWall", darkWall)
    property bool awake: false       // the choices from last time have been read
    Component.onCompleted: awake = true
    function suitWall() {
        if (!awake || !walls.some(w => w.id === wall) || paleWall === (look === "light")) return
        if (look === "light") { darkWall = wall; wall = "ice" } else wall = darkWall
    }
    onEffectsChanged: { Desk.save("effects", effects); Desk.windowMotion(Theme.pace) }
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

    // "own" is a picture from Pref.ownWall and "plain" the color in Pref.plainColor.
    readonly property var walls: [
        { id: "dark", name: "Sapphire" }, { id: "crystal", name: "Platinum" }, { id: "monolith", name: "Monolith" }, { id: "silk", name: "Silk" },
        { id: "eclipse", name: "Eclipse" }, { id: "deep", name: "Deep glass" }, { id: "formation", name: "Formation" }, { id: "ice", name: "Ice" }, { id: "pearl", name: "Pearl" }]
    readonly property bool paleWall: wall === "ice" || wall === "pearl"     // names on the desktop turn dark

    // `page` is the app's own file, such as "HubApp.qml", and `size` its window: [width, height, least width].
    // `later` says plainly what a not-yet-built app will do and when it comes.
    readonly property var ownApps: [
        { id: "hub", name: "BMC Hub", group: 0, page: "HubApp.qml", size: [1120, 700, 780] },
        { id: "files", name: "Files", group: 0 },
        { id: "toolbox", name: "BMC+ Toolbox", group: 0, page: "ToolboxApp.qml", size: [960, 640, 700] },
        { id: "settings", name: "Settings", group: 0 },
        { id: "brave", name: "Brave", group: 1, later: "Your web browser isn’t in this copy of bmcOS.", when: "Get it from the Toolbox" },
        { id: "obs", name: "OBS Studio", group: 1, later: "Records and goes live, linked to BMC Hub.", when: "Get it from the Toolbox" },
        { id: "photoshop", name: "Photoshop", group: 1, later: "Open your Photoshop 2023 installer from Files. It hasn’t been tested on bmcOS yet, and a laptop with 4 GB of memory may be too small for it.", when: "Not installed" },
        { id: "res", name: "DaVinci Resolve", group: 1, hint: "Stronger laptops", later: "Resolve asks for 32 GB of memory and a separate graphics chip.", when: "Comes with a stronger laptop" },
        { id: "text", name: "Text Editor", group: 2 }, { id: "photos", name: "Photos", group: 2 }, { id: "player", name: "Player", group: 2 },
        { id: "calc", name: "Calculator", group: 2 }, { id: "recorder", name: "Recorder", group: 2 }, { id: "terminal", name: "Terminal", group: 2, later: "The command line.", when: "Get it from the Toolbox" },
        { id: "mail", name: "Mail", group: 2, page: "MailApp.qml", size: [1060, 660, 640] },
        { id: "calendar", name: "Calendar", group: 2, page: "CalendarApp.qml", size: [1040, 660, 560] },
        { id: "notes", name: "Notes", group: 2, page: "NotesApp.qml", size: [860, 580, 520] },
        { id: "clock", name: "Clock", group: 2, page: "ClockApp.qml", size: [560, 600, 480] },
        { id: "camera", name: "Camera", group: 2, page: "CameraApp.qml", size: [820, 620, 620] },
        { id: "phones", name: "Phones", group: 2, page: "PhonesApp.qml", size: [860, 620, 700] },
        { id: "voice", name: "Voice Recorder", group: 2, page: "VoiceApp.qml", size: [620, 600, 440] },
        { id: "pdf", name: "PDF Reader", group: 2, page: "PdfApp.qml", size: [980, 680, 560] },
        { id: "fonts", name: "Fonts", group: 2, page: "FontsApp.qml", size: [900, 600, 620] },
        { id: "disks", name: "Disks", group: 2, page: "DisksApp.qml", size: [760, 540, 600] },
        { id: "tasks", name: "Task Manager", group: 2, page: "TasksApp.qml", size: [860, 580, 640] },
        { id: "help", name: "Help", group: 2, page: "HelpApp.qml", size: [820, 580, 600] },
        { id: "shared", name: "BMC Shared", group: 3 },
        { id: "trash", name: "Trash", group: 9 }]
    // Apps people add keep their own icon. One that already has a place, like Photoshop, takes it.
    readonly property var apps: ownApps.filter(a => a.group < 2)
        .concat(Programs.installed.filter(a => !ownApps.some(o => o.id === a.id)).map(a => ({ id: a.id, name: a.name, group: 1, icon: a.icon })))
        .concat(ownApps.filter(a => a.group > 1))
    property Connections arrivals: Connections {
        target: Programs
        function onArrived(id, name) { shell.meet(id, name) }
    }
    // A new app gets a shortcut on the desktop, and one note, also when an installer brings several or reports twice.
    property var newcomers: []
    property var met: ({})
    function meet(id, name) {
        if (Date.now() - (met[id] ?? 0) < 60000) return
        met[id] = Date.now(); newcomers = newcomers.concat([{ id: id, name: name }]); introduce.restart()
    }
    property Timer introduce: Timer {
        interval: 1200
        onTriggered: {
            const l = shell.newcomers; shell.newcomers = []
            if (Pref.deskApps) for (const a of l) Files.putApp(a.id, a.name)
            const where = Pref.deskApps ? (l.length > 1 ? "They’re on your desktop." : "It’s on your desktop.") : l.length > 1 ? "Find them with Search." : "Find it with Search."
            const out = l.filter(a => !shell.docked.includes(a.id))
            shell.notify("check", l.length > 1 ? l.length + " apps are installed" : l[0].name + " is installed", l.length > 1 ? l.map(a => a.name).join(", ") + ". " + where : where,
                (l.length > 1 ? [] : [{ name: "Open", go: () => shell.open(l[0].id) }]).concat(out.length ? [{ name: "Add to dock", go: () => { for (const a of out) shell.dockIn(a.id) } }] : []))
        }
    }
    // Once an app is gone, so are its shortcuts and its place in the dock. The places bmcOS keeps for some apps stay.
    property Timer goodbye: Timer {
        interval: 1500
        onTriggered: {
            for (const id of Files.shortcuts()) if (!shell.here(id)) Files.takeApp(id)
            shell.docked = shell.docked.filter(id => id === "|" || shell.app(id))
        }
    }
    property Connections leavings: Connections { target: Toolbox; function onRemoved() { shell.goodbye.restart() } }
    property Connections leavingsToo: Connections { target: Windows; function onRemoved() { shell.goodbye.restart() } }
    function here(id) { return Programs.has(id) || (app(id) !== undefined && !app(id).later) }     // it can be opened now
    // What a right click on an app offers, wherever that app shows.
    function appRows(id) {
        const mine = (Files.items, Files.shortcuts().includes(id))
        return [mine ? { name: "Remove from the desktop", icon: "close", go: () => Files.takeApp(id) } : { name: "Add to desktop", icon: "desktop", go: () => Files.putApp(id, app(id)?.name ?? id) },
            docked.includes(id) ? { name: "Remove from the dock", icon: "close", go: () => undock(id) } : { name: "Add to dock", icon: "dock", go: () => dockIn(id) }]
    }
    // A shortcut goes by its app's name. Its ending says nothing to a person.
    function shown(name) { return name.endsWith(".shortcut") ? name.slice(0, -9) : name }
    property var docked: Desk.load("docked", ["hub", "files", "toolbox", "settings", "|", "brave", "obs", "photoshop", "|", "shared"])   // in order, "|" is a gap
    onDockedChanged: Desk.save("docked", docked)
    // New ones join the group before the last gap, next to the other added apps.
    function dockIn(id) { if (docked.includes(id)) return; const l = docked.slice(), g = l.lastIndexOf("|"); l.splice(g < 0 ? l.length : g, 0, id); docked = l }
    function undock(id) { docked = docked.filter(x => x !== id) }

    // The control center and the top bar, as they were arranged. Tiles.qml has everything that can be in them.
    readonly property var firstControls: [
        { id: "wifi", size: "w" }, { id: "playing", size: "b" }, { id: "bluetooth", size: "w" }, { id: "volume", size: "l" }, { id: "brightness", size: "l" },
        { id: "quiet", size: "w" }, { id: "power", size: "w" }, { id: "shot", size: "s" }, { id: "record", size: "s" }, { id: "dark", size: "s" }, { id: "lock", size: "s" }]
    property var controls: tidy(Desk.load("controls", ""))
    property var barControls: Desk.load("barControls", [])
    onControlsChanged: Desk.save("controls", JSON.stringify(controls))
    onBarControlsChanged: Desk.save("barControls", barControls)
    function tidy(text) {
        try {
            const seen = {}, l = JSON.parse(text).filter(c => c && typeof c.id === "string" && ["s", "w", "b", "l"].includes(c.size) && !seen[c.id] && (seen[c.id] = true)).map(c => ({ id: c.id, size: c.size }))
            return l.slice(0, 80)
        } catch (e) { return firstControls }
    }
    function editControls() { pane = "controls" }
    function resetControls() { controls = firstControls; barControls = [] }

    // Files and folders kept in the dock.
    property var pins: Desk.load("pins", [])
    onPinsChanged: Desk.save("pins", pins)
    function unpin(path) { pins = pins.filter(p => p !== path) }
    function pin(paths) {
        const apps = paths.map(p => Files.appAt(p)).filter(id => id && app(id))       // a shortcut stands for its app
        for (const id of apps) dockIn(id)
        paths = paths.filter(p => !Files.appAt(p))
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
    property var places: Desk.load("places", [])      // folders added to the sidebar in Files
    onPlacesChanged: Desk.save("places", places)
    // Files waiting for a phone to be picked, in Phones.
    property var phoneFiles: []
    property string phonesPage: "send"
    function sendToPhone(paths) { phoneFiles = phoneFiles.concat(paths.filter(p => !phoneFiles.includes(p))); phonesPage = "send"; open("phones") }
    function terminal(folder) { Programs.start("terminal", ["--working-directory=" + folder]) }
    // Everything that is dropped goes through one mover, so closing a window never stops it halfway.
    property Browser mover: Browser { onProblemChanged: if (problem) shell.notify("info", "Files", problem) }
    function land(files, to, ours) { mover.bring(files, to, Desk.ctrl(), ours) }
    function bin(paths) {
        const far = paths.filter(p => Shared.has(p))   // the shared drive has its own trash
        if (far.length) { Shared.bin(far); paths = paths.filter(p => !far.includes(p)); if (!paths.length) return }
        const done = paths.filter(p => Files.moveToTrash(p)).length
        if (done) Audio.play("trash")
        if (done < paths.length) notify("info", "Files", "Something couldn’t be moved to the trash.")
    }

    property ListModel openApps: ListModel {}
    property ListModel notices: ListModel {}
    property bool unseen: false
    property int waitingNotes: 0        // the lock screen shows how many, when that is chosen
    onUnseenChanged: if (!unseen) { waitingNotes = 0; Desk.save("waiting", 0) }
    property string settingsPage: "look"

    // Settings, opened on one page with one row pointed out.
    property string settingsRow
    function openSetting(page, title) { settingsRow = ""; open("settings", page); settingsRow = title ?? "" }
    // Reads its own choices again after a reset, a saved look or a setup file.
    property Connections again: Connections {
        target: Pref
        function onShellReset() {
            for (const k of ["look", "effects", "wall", "highlight", "moving", "motion", "dockGrows", "dockLeft", "dockSize", "dockHides", "clock24", "lockAfter", "sounds", "startSound", "widgets", "recSound", "docked"])
                shell[k] = Desk.load(k, k === "effects" ? (Sys.lightPicked ? "light" : "full") : Pref.normal(k))
        }
    }

    // Backgrounds of the founder's own. The picture is copied in first, so it stays when the original moves.
    function useWall(path) { waiting = true; Store.addWalls([path]) }
    function showWall(path) { Pref.ownWall = path; wall = "own" }
    function nextWall() {
        const l = Pref.ownWalls.length > 1 ? Pref.ownWalls : []
        if (l.length) showWall(l[(l.indexOf(Pref.ownWall) + 1) % l.length])
        else { const i = walls.findIndex(w => w.id === wall); wall = walls[(i + 1) % walls.length].id }
    }
    property bool waiting: false
    signal raise(string id, string file)
    signal toast(string icon, string title, string body, var acts)   // acts: [{name, go}]

    function app(id) { return apps.find(a => a.id === id) }
    function isOpen(id) { return find(id) >= 0 || Programs.open[id] > 0 }
    function find(id) { for (let i = 0; i < openApps.count; i++) if (openApps.get(i).appId === id) return i; return -1 }
    function open(id, page) {
        if (!app(id)) return
        pane = ""
        if (id === "recorder") { capture("record"); return }
        if (id === "shared") { openWith("files", Shared.at); return }
        if (Programs.has(id)) { if (!isOpen(id)) launch(id); Programs.show(id); return }
        if (id === "mail") { openWith(id, page ?? ""); return }     // a page is an address to write to
        if (id === "phones" && page) { phonesPage = page; page = "" }
        if (page) id === "toolbox" ? toolboxPage = page : settingsPage = page
        openWith(id, "")
    }
    // An app comes to the front when it is already open; the text editor gets a window for every file.
    property int made: 0
    property var latest: ({})         // app id -> the window used last
    function openWith(id, file) {
        if (find(id) >= 0 && !(id === "text" && file)) raise(id, file)
        else fresh(id, file)
    }
    function fresh(id, file) { latest[id] = ++made; openApps.append({ appId: id, file: file, key: made }) }
    function current(id) { for (let i = openApps.count - 1, any = -1; i >= 0; i--) { const w = openApps.get(i); if (w.appId !== id) continue; if (w.key === latest[id]) return w.key; if (any < 0) any = i; if (find(id) === i) return openApps.get(any).key } return -1 }
    function another(id) {            // one more window
        pane = ""
        if (Programs.has(id)) { launch(id); Programs.start(id, id === "brave" ? ["--new-window"] : []) }
        else ["files", "text"].includes(id) ? fresh(id, "") : open(id)
    }
    function quit(id) { Programs.has(id) ? Programs.closeAll(id) : shut(id) }
    signal shut(string id)
    function reveal(path) { fresh("files", path.slice(0, path.lastIndexOf("/")) || "/") }
    // The app being started, until its window is there.
    property string starting
    property Timer patience: Timer { interval: 12000; onTriggered: shell.starting = "" }
    function launch(id) { starting = id; patience.restart() }
    property Connections arrived: Connections { target: Programs; function onChanged() { if (shell.starting && Programs.open[shell.starting] > 0) shell.starting = "" } }
    function openFile(path, kind) {
        pane = ""
        if (kind === "app") {
            const id = Files.appAt(path)
            if (id && app(id)) open(id); else notify("info", shown(path.split("/").pop()), "That app isn’t on this laptop anymore.")
            return
        }
        if (kind !== "folder") remember(path)
        const other = kind === "folder" ? "" : AppCare.opener(kind, path)      // chosen in Settings, Apps
        if (other && Programs.has(other)) { Programs.start(other, [path]); return }
        if (kind === "folder") openWith("files", path)
        else if (kind === "zip") unzip(path)
        else if (kind === "picture") openWith("photos", path)
        else if (kind === "video" || kind === "sound") openWith("player", path)
        else if (kind === "text") openWith("text", path)
        else if (kind === "pdf" || kind === "calendar") openWith(kind, path)
        else if (kind === "font") openWith("fonts", path)
        else if (kind === "program") Windows.run(path)
        else notify("info", path.split("/").pop(), "No app here opens this kind of file yet.")
    }
    property Browser unzipper: Browser {
        onProblemChanged: if (problem) shell.notify("info", "ZIP", problem)
        onMade: path => shell.reveal(path)
        onLocked: file => { shell.zipWaiting = file; shell.fresh("files", file.slice(0, file.lastIndexOf("/"))) }
    }
    property string zipWaiting        // Files asks for its password
    function unzip(path) { unzipper.unpack(path) }
    function closed(key) { for (let i = 0; i < openApps.count; i++) if (openApps.get(i).key === key) { openApps.remove(i); return } }
    function toggle(name) { if (inside) pane = pane === name ? "" : name }
    function flip(list, id) { return list.includes(id) ? list.filter(x => x !== id) : list.concat([id]) }

    // A date the way Settings says: Dec 30, 2026 or in numbers. `brief` leaves the year out where that still reads well.
    function day(when, brief) { return Qt.formatDate(when, ({ us: brief ? "M/d" : "M/d/yyyy", eu: brief ? "d/M" : "d/M/yyyy", iso: brief ? "MM-dd" : "yyyy-MM-dd" })[Pref.dateStyle] ?? (brief ? "MMM d" : "MMM d, yyyy")) }
    property var recent: Desk.load("recent", [])          // files opened lately, for search
    function remember(path, kind) { if (Pref.recents) { recent = [path].concat(recent.filter(p => p !== path)).slice(0, 12); Desk.save("recent", recent) } }
    property Connections forgetting: Connections { target: Pref; function onRecentsChanged() { if (!Pref.recents) { shell.recent = []; Desk.save("recent", []) } } }

    // Quiet by hand, or by itself while recording, in full screen or at night.
    readonly property bool quietNow: quietTime || (Pref.quietRecording && Capture.recording) || (Pref.quietFull && filled) || (Pref.quietNight && nightHours)
    property bool nightHours: false
    property Timer clockwork: Timer { interval: 30000; running: true; repeat: true; triggeredOnStart: true; onTriggered: { const h = new Date().getHours(), a = Pref.quietFrom, b = Pref.quietTo; shell.nightHours = a === b || (a < b ? h >= a && h < b : h >= a || h < b) } }
    property var noteFrom: ({})      // apps that have sent something, for their own choices in Settings
    // `app` is the app's name when it comes from one. Settings decides for each: pop-ups and sound, quiet pop-ups, only the list, or nothing.
    function notify(icon, title, body, acts, app, urgent) {
        const level = app ? Pref.noteApps[app] ?? "all" : "all"
        if (app && !noteFrom[app]) { noteFrom[app] = true; noteFromChanged() }
        if (level === "off") return
        notices.insert(0, { icon: icon, title: title, body: body, at: Date.now() })
        while (notices.count > 30) notices.remove(30)
        if (pane !== "notes") { unseen = true; Desk.save("waiting", ++waitingNotes) }
        if (level === "list" || (quietNow && !urgent)) return
        if (level === "all" && Pref.noteSound) Audio.play("notify")
        if (Pref.flash) flash()
        toast(icon, title, body, acts ?? [])
    }
    signal flash()
    // A screen that was just plugged in: more room, the same picture, or only the new one.
    property var newScreen: null
    function useScreen(how) {
        const it = Screens.list.find(s => s.name === newScreen?.name), others = Screens.list.filter(s => s.name !== it?.name)
        if (!it || !others.length) return
        const main = others.find(s => s.built) ?? others.find(s => s.main) ?? others[0]
        if (how === "mirror") { Screens.setOn(it.name, true); Screens.mirror(it.name, main.name) }
        else { Screens.mirror(it.name, ""); Screens.setOn(it.name, true); if (how === "only") for (const o of others) Screens.setOn(o.name, false); else Screens.place(it.name, "right") }
    }
    property rect dockPlace           // where the dock sits, for the look around
    function lookAround() { pane = "tour" }
    function lock() { if (inside) { pane = ""; Desk.lock() } }
    function enter() { stage = "desk"; Audio.play("click") }
    function signIn() { if (inside) pane = "signin" }   // the shared BMC+ sign-in, over whatever is open
    // Panels get out of the picture first.
    property string wanted
    property Timer shutter: Timer { interval: 260; onTriggered: Capture.screen(shell.wanted !== "screen") }
    // "screen" takes a picture at once. "part" and "record" open the chooser. While something is recorded or counted down, "record" stops it.
    function capture(what) {
        const wait = pane !== ""
        pane = ""
        if (what === "record" && (Capture.recording || snipping)) { snipping ? unsnip() : Capture.stopRecording(); return }
        if (what === "record" && Capture.finishing) return
        if (what !== "screen") snipVideo = what === "record"
        wanted = what
        shutter.interval = wait ? 260 : 1
        shutter.restart()
    }
    function skipSetup() { Account.startTrial(); Desk.lockOnStart(true); enter() }
}
