pragma Singleton
import QtQuick
import BMC.System
// Saved window layouts: which apps are open, where, and on which workspace. Opening one starts what is missing and
// puts every window in its place.
QtObject {
    id: l
    property var saved: { try { return JSON.parse(Desk.load("layouts", "[]")) } catch (e) { return [] } }
    onSavedChanged: Desk.save("layouts", JSON.stringify(saved))
    property var own: ({})            // our windows: key -> {app, title, file}
    readonly property bool working: waiting.length > 0
    property var waiting: []          // places that have no window yet
    property var used: []             // windows that already have their place
    property int tries: 0
    property bool opened: false
    property string saving

    // Each window with the app it belongs to. Ours all come from one program, so they are told apart by title.
    readonly property var windows: Spaces.windows.map(w => {
        const mine = w.own ? Object.values(own).find(o => o.title === w.title) : null
        return Object.assign({}, w, { app: w.own ? mine?.app ?? "" : Programs.appOf(w.app), file: mine?.file ?? "" })
    }).filter(w => w.app && Shell.app(w.app))

    function save(name) { saving = name.trim() || "Layout " + (saved.length + 1); Spaces.look() }
    function rename(at, name) { if (name.trim()) saved = saved.map((x, i) => i === at ? Object.assign({}, x, { name: name.trim() }) : x) }
    function remove(at) { saved = saved.filter((_, i) => i !== at) }
    function open(at) {
        const s = saved[at]
        if (!s) return
        if (Pref.spaces < s.spaces) Pref.spaces = s.spaces
        used = []; tries = 0; opened = false; waiting = s.windows.slice(); go = s.now
        Spaces.look()
    }
    property int go: 0
    property Connections heard: Connections {
        target: Spaces
        function onSeen() {
            if (l.saving) {
                const name = l.saving, one = { name: name, spaces: Spaces.count, now: Spaces.now, windows: l.windows.map(w => ({ app: w.app, title: w.title, file: w.file, space: w.space, x: w.x, y: w.y, w: w.w, h: w.h, full: w.full, big: w.big, small: w.small, screen: w.screen })) }
                l.saving = ""
                if (!one.windows.length) { Shell.notify("windows", "Nothing to save yet", "Open the apps you want in it first."); return }
                const at = l.saved.findIndex(x => x.name === name)
                l.saved = at < 0 ? l.saved.concat([one]) : l.saved.map((x, i) => i === at ? one : x)
                return
            }
            if (l.waiting.length) l.settle()
        }
    }
    function settle() {
        const pairs = Spaces.match(waiting, windows.filter(w => !used.includes(w.id)))
        if (pairs.length) {
            Spaces.put(pairs.map(p => Object.assign({}, waiting[p.place], { id: p.id })))
            used = used.concat(pairs.map(p => p.id))
            waiting = waiting.filter((_, i) => !pairs.some(p => p.place === i))
        }
        if (!opened) {
            opened = true
            for (const w of waiting) {
                if (Programs.has(w.app)) Programs.start(w.app, w.app === "brave" ? ["--new-window"] : [])
                else Shell.fresh(w.app, w.file && Files.kindAt(w.file) ? w.file : "")
            }
        }
        if (!waiting.length || ++tries > 14) { waiting = []; Spaces.go(go) }
        else again.restart()
    }
    property Timer again: Timer { interval: l.tries < 4 ? 700 : 2000; onTriggered: Spaces.look() }
}
