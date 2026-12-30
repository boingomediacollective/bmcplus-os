pragma Singleton
import QtQuick
import BMC.System

// Everything that can sit in the control center or the top bar. To add one, add an entry:
//   id, name, group, icon   (icon may be a function)
//   sizes   s small, w wide, b big, l as wide as the control center. The first one is used when it's added.
//   has()   this laptop has it. Leave out when it always does.
//   on()    lit up. Leave out for something that only does something when pressed.
//   state() the second line on a wide one
//   tap()   pressed. page: what opens beside it in the control center, from ControlPage.qml
//   level() and slide(v): a slider from 0 to 1.  face: a file of its own for the whole tile
QtObject {
    id: t
    readonly property var groups: ["Connections", "Sound", "Display", "Focus and time", "Battery and power", "Capture", "Accessibility", "Desktop", "This laptop", "Apps"]
    readonly property var list: [
        { id: "wifi", name: "Wi-Fi", group: 0, icon: () => Net.wired ? "cable" : Net.on && Net.current ? "wifi" : "wifi-off", sizes: ["w", "s", "l"], has: () => Net.available || Net.wired, on: () => Net.on || Net.wired,
          state: () => Net.wired ? "Cable" : !Net.on ? "Off" : Net.current || "Not connected", tap: () => Net.available ? Net.setOn(!Net.on) : 0, page: "wifi" },
        { id: "bluetooth", name: "Bluetooth", group: 0, icon: "bluetooth", sizes: ["w", "s", "l"], has: () => Blue.available, on: () => Blue.on,
          state: () => !Blue.on ? "Off" : Blue.known.filter(d => d.connected).map(d => d.name).join(", ") || "On", tap: () => Blue.setOn(!Blue.on), page: "bluetooth" },
        { id: "flight", name: "Flight mode", group: 0, icon: "plane", sizes: ["s", "w"], has: () => Net.available || Blue.available, on: () => Links.flight, state: () => Links.flight ? "On" : "Off", tap: () => Links.setFlight(!Links.flight) },
        { id: "hotspot", name: "Hotspot", group: 0, icon: "hotspot", sizes: ["s", "w"], has: () => Net.available, on: () => Links.hotspot, state: () => Links.hotspot ? "Password: " + Links.hotspotKey : "Off", tap: () => Links.setHotspot(!Links.hotspot) },
        { id: "volume", name: "Sound", group: 1, icon: () => Audio.muted ? "mute" : "sound", sizes: ["l", "w"], has: () => Audio.available, on: () => !Audio.muted, state: () => Audio.muted ? "Muted" : Math.round(Audio.volume * 100) + "%",
          tap: () => Audio.muted = !Audio.muted, level: () => Audio.muted ? 0 : Audio.volume, slide: v => { Audio.muted = false; Audio.volume = v }, page: "sound" },
        { id: "mute", name: "Mute", group: 1, icon: "mute", sizes: ["s"], has: () => Audio.available, on: () => Audio.muted, tap: () => Audio.muted = !Audio.muted },
        { id: "mic", name: "Microphone", group: 1, icon: "mic", sizes: ["s", "w"], has: () => Mixer.inputs.length > 0, on: () => { const m = Mixer.inputs.find(i => i.now); return m ? !m.muted : false },
          state: () => { const m = Mixer.inputs.find(i => i.now); return !m ? "None in use" : m.muted ? "Muted" : m.name }, tap: () => { const m = Mixer.inputs.find(i => i.now); if (m) Mixer.setMuted(m.id, !m.muted) }, page: "sound" },
        { id: "playing", name: "Now playing", group: 1, icon: "music", sizes: ["b", "l"], face: "PlayingTile.qml", state: () => Playing.title || "Nothing is playing", tap: () => Playing.toggle() },
        { id: "brightness", name: "Brightness", group: 2, icon: "sun", sizes: ["l", "w"], has: () => Sys.hasBrightness, state: () => Math.round(Sys.brightness * 100) + "%", level: () => Sys.brightness, slide: v => Sys.brightness = v },
        { id: "dark", name: "Dark look", group: 2, icon: "half", sizes: ["s", "w"], on: () => Shell.look === "dark", state: () => Shell.look === "dark" ? "On" : "Off", tap: () => Shell.look = Shell.look === "dark" ? "light" : "dark" },
        { id: "warm", name: "Warm screen", group: 2, icon: "warm", sizes: ["s", "w"], on: () => Pref.night !== "off", state: () => ({ off: "Off", always: "On", hours: "In the evening" })[Pref.night], tap: () => Pref.night = Pref.night === "off" ? "always" : "off" },
        { id: "screenoff", name: "Screen off", group: 2, icon: "screen", sizes: ["s"], tap: () => { Shell.pane = ""; Screens.off() } },
        { id: "quiet", name: "Do not disturb", group: 3, icon: "moon", sizes: ["w", "s"], on: () => Shell.quietTime, state: () => Shell.quietTime ? "No pop-ups" : "Off", tap: () => Shell.quietTime = !Shell.quietTime },
        { id: "clock", name: "Clock", group: 3, icon: "clock", sizes: ["w", "b"], face: "ClockTile.qml", state: () => "", tap: () => Shell.app("clock") ? Shell.open("clock") : 0 },
        { id: "battery", name: "Battery", group: 4, icon: "battery", sizes: ["w", "s"], has: () => Sys.hasBattery, state: () => Sys.battery + "%" + (Sys.charging ? ", plugged in" : ""), tap: () => Shell.open("settings", "power") },
        { id: "power", name: "Power", group: 4, icon: "bolt", sizes: ["w", "s"], state: () => t.modes[Sys.mode], tap: () => { const m = t.modeOrder; Sys.mode = m[(m.indexOf(Sys.mode) + 1) % m.length] }, page: "power" },
        { id: "shot", name: "Screenshot", group: 5, icon: "crop", sizes: ["s", "w"], state: () => "Choose what to keep", tap: () => Shell.capture("part") },
        { id: "shotall", name: "Whole screen", group: 5, icon: "camera", sizes: ["s", "w"], state: () => "Take it now", tap: () => Shell.capture("screen") },
        { id: "record", name: "Record", group: 5, icon: "record", sizes: ["s", "w"], on: () => Capture.recording, state: () => Capture.recording ? "Stop" : "Screen and sound", tap: () => Shell.capture("record") },
        { id: "textsize", name: "Text size", group: 6, icon: "text", sizes: ["l", "w"], state: () => Pref.textScale + "%", level: () => (Pref.textScale - 85) / 65, slide: v => Pref.textScale = 85 + Math.round(v * 13) * 5 },
        { id: "contrast", name: "More contrast", group: 6, icon: "contrast", sizes: ["s", "w"], on: () => Pref.contrast, state: () => Pref.contrast ? "On" : "Off", tap: () => Pref.contrast = !Pref.contrast },
        { id: "solid", name: "Less glass", group: 6, icon: "window", sizes: ["s", "w"], on: () => Pref.solid, state: () => Pref.solid ? "On" : "Off", tap: () => Pref.solid = !Pref.solid },
        { id: "magnifier", name: "Magnifier", group: 6, icon: "zoom", sizes: ["s", "w"], on: () => Pref.magnifier, state: () => Pref.magnifier ? "On" : "Off", tap: () => Pref.magnifier = !Pref.magnifier },
        { id: "reader", name: "Read aloud", group: 6, icon: "voice", sizes: ["s", "w"], has: () => Tune.hasReader, on: () => Pref.reader, state: () => Pref.reader ? "On" : "Off", tap: () => Pref.reader = !Pref.reader },
        { id: "keys", name: "Screen keyboard", group: 6, icon: "keyboard", sizes: ["s", "w"], has: () => Tune.hasScreenKeys, on: () => Pref.screenKeys, state: () => Pref.screenKeys ? "On" : "Off", tap: () => Pref.screenKeys = !Pref.screenKeys },
        { id: "still", name: "Less motion", group: 6, icon: "motion", sizes: ["s", "w"], on: () => Theme.motion === "off", state: () => Theme.motion === "off" ? "On" : "Off", tap: () => Shell.motion = Theme.motion === "off" ? "" : "off" },
        { id: "desktop", name: "Show desktop", group: 7, icon: "desktop", sizes: ["s", "w"], state: () => "Move windows away", tap: () => { Shell.pane = ""; Programs.clearDesk() } },
        { id: "windows", name: "All windows", group: 7, icon: "grid", sizes: ["s", "w"], state: () => "See them side by side", tap: () => { Shell.pane = ""; Desk.overview() } },
        { id: "spaces", name: "Workspaces", group: 7, icon: "windows", sizes: ["s", "w"], state: () => Pref.spaces + (Pref.spaces === 1 ? " workspace" : " workspaces"), tap: () => Shell.pane = "spaces" },
        { id: "clips", name: "Clipboard history", group: 7, icon: "clipboard", sizes: ["s", "w"], state: () => Clips.on ? Clips.list.length + " kept" : "Off", tap: () => Shell.pane = "clips" },
        { id: "widgets", name: "Widgets", group: 7, icon: "sliders", sizes: ["s", "w"], state: () => Shell.widgets.length + " on the desktop", tap: () => Shell.pane = "widgets" },
        { id: "wall", name: "Next background", group: 7, icon: "picture", sizes: ["s", "w"], state: () => Shell.walls.find(w => w.id === Shell.wall)?.name ?? "Your own", tap: () => Shell.nextWall() },
        { id: "lock", name: "Lock", group: 8, icon: "lock", sizes: ["s", "w"], state: () => "Windows key and L", tap: () => Shell.lock() },
        { id: "sleep", name: "Sleep", group: 8, icon: "sleep", sizes: ["s", "w"], state: () => "Wakes up locked", tap: () => { Shell.pane = ""; Sys.sleep() } },
        { id: "restart", name: "Restart", group: 8, icon: "restart", sizes: ["s", "w"], state: () => "", tap: () => Sys.restart() },
        { id: "shutdown", name: "Shut down", group: 8, icon: "power", sizes: ["s", "w"], state: () => "", tap: () => Sys.powerOff() },
        { id: "settings", name: "Settings", group: 8, icon: "sliders", sizes: ["s", "w"], state: () => "Every choice", tap: () => Shell.open("settings") }]
    readonly property var modes: ({ auto: "Automatic", edit: "Edit", render: "Render", live: "Live", quiet: "Quiet" })
    readonly property var modeOrder: ["auto", "edit", "render", "live", "quiet"]
    // Every app can be one too.
    readonly property var all: list.concat(Shell.apps.filter(a => a.id !== "settings" && a.id !== "recorder").map(a => ({ id: "app:" + a.id, name: a.name, group: 9, app: a.id, sizes: ["s", "w"], state: () => "Open", tap: () => Shell.open(a.id) })))
    function find(id) { return all.find(x => x.id === id) }
    function works(x) { return !!x && (!x.has || x.has()) }
    function icon(x) { return typeof x.icon === "function" ? x.icon() : x.icon ?? "" }
    readonly property var names: ({ s: "Small", w: "Wide", b: "Big", l: "Full width" })

    // How many columns and rows each size takes, and where a list of them lands: the first free place, like filling a shelf.
    readonly property var spans: ({ s: [1, 1], w: [2, 1], b: [2, 2], l: [4, 1] })
    function pack(sizes) {
        const taken = {}, out = []
        let rows = 0
        for (const size of sizes) {
            const [w, h] = spans[size] ?? [1, 1]
            place: for (let y = 0; ; y++) for (let x = 0; x + w <= 4; x++) {
                let free = true
                for (let i = 0; i < w && free; i++) for (let j = 0; j < h && free; j++) free = !taken[(x + i) + "," + (y + j)]
                if (!free) continue
                for (let i = 0; i < w; i++) for (let j = 0; j < h; j++) taken[(x + i) + "," + (y + j)] = true
                out.push({ x: x, y: y, w: w, h: h }); rows = Math.max(rows, y + h)
                break place
            }
        }
        return { spots: out, rows: rows }
    }
}
