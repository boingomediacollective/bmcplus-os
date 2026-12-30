.pragma library
// How a laptop's health and its crash reports are worded, in Settings and in BMC Hub. No screens and no network here.
// The facts come from a laptop and may be old or incomplete, so anything missing is left out.

const num = v => typeof v === "number" && isFinite(v) ? v : null
const GOOD = "good", WAIT = "wait", LIVE = "live"
function size(bytes) { const g = bytes / 1e9; return g >= 1000 ? (g / 1000).toFixed(1) + " TB" : g >= 10 ? Math.round(g) + " GB" : g.toFixed(1) + " GB" }

// [{id, icon, name, value, tone, about}]. `about` says what to do, and is only there when there is something to do.
function checks(f) {
    const out = [], put = (id, icon, name, value, tone, about) => out.push({ id: id, icon: icon, name: name, value: value, tone: tone, about: tone === GOOD ? "" : about })
    if (!f) return out
    const b = f.battery, d = f.drive, s = f.space, m = f.memory, h = f.heat, p = f.safe
    if (b && num(b.health) !== null) put("battery", "battery", "Battery", "Holds " + b.health + "% of when it was new" + (num(b.cycles) ? ", " + b.cycles + " charges" : ""), b.health < 50 ? LIVE : b.health < 70 ? WAIT : GOOD,
        b.health < 50 ? "It runs out fast now. A new battery helps." : "It runs out sooner than it used to.")
    else if (b) put("battery", "battery", "Battery", "Works. It doesn’t say how worn it is", GOOD)
    if (d) {
        const used = num(d.used), bad = num(d.bad)
        if (d.failing) put("drive", "disk", "Drive", "Warns that it may fail", LIVE, "Copy your files to the shared drive now, then replace it.")
        else if (used !== null) put("drive", "disk", "Drive", used >= 100 ? "Past the life it was made for" : (d.kind === "mmc" ? "Up to " : "") + used + "% of its life used", used >= 100 ? LIVE : used >= 80 ? WAIT : GOOD,
            used >= 100 ? "It may stop without warning. Copy your files to the shared drive and replace it." : "Keep copies of important files, and plan for a new one.")
        else if (bad) put("drive", "disk", "Drive", bad === 1 ? "1 spot can’t be used anymore" : bad + " spots can’t be used anymore", WAIT, "Keep copies of important files. If the number grows, replace the drive.")
        else put("drive", "disk", "Drive", "Works. It doesn’t say how worn it is", GOOD)
    }
    if (s && num(s.total) && num(s.free) !== null) {
        const part = s.free / s.total
        put("space", "folder", "Space", size(s.free) + " free of " + size(s.total), part < .05 || s.free < 2e9 ? LIVE : part < .12 ? WAIT : GOOD,
            part < .05 || s.free < 2e9 ? "Updates and saving can fail. Clean up in Settings, Storage." : "It’s filling up. Settings, Storage shows what takes room.")
    }
    if (m && num(m.total)) {
        const waits = num(m.waits) ?? 0
        put("memory", "chip", "Memory", waits >= 10 ? "Too full" : size(m.free) + " free of " + size(m.total), waits >= 40 ? LIVE : waits >= 10 ? WAIT : GOOD, "Apps are waiting for memory. Closing a few makes it faster.")
    }
    if (h && num(h.now)) put("heat", "sun", "Heat", h.now + "°C, at most " + h.top + "°C", h.top >= 100 ? LIVE : h.top >= 92 ? WAIT : GOOD, "It gets very hot, which makes it slow. Keep the vents free and don’t use it on a blanket.")
    if (p) {
        const off = [p.firewall === false ? "Firewall" : "", p.defender === false ? "defender" : ""].filter(x => x)
        put("safe", "shield", "Protection", off.length ? off.join(" and ").replace(/^./, c => c.toUpperCase()) + " not running" : "Firewall and defender running", off.length ? WAIT : GOOD, "Look in Settings, Firewall and defender. If it stays, restart the laptop.")
    }
    return out
}
// The worst of them: good, wait or live.
function mood(list) { return list.some(c => c.tone === LIVE) ? LIVE : list.some(c => c.tone === WAIT) ? WAIT : GOOD }

const NAMES = { "bmc-shell": "The desktop", kscreenlocker_greet: "The lock screen", kwin_wayland: "The window manager", "bmc-guard": "The defender", "bmc-lockd": "The lock", "bmc-apps": "The app installer",
    "bmcplus-lost": "Lost laptop help", "bmcplus-guard": "The defender", "bmcplus-firewall": "The firewall", "bmcplus-disk": "Updates and drives", "bmcplus-session": "The desktop", "bmcplus-health": "Health and reports",
    brave: "Brave", obs: "OBS", Xwayland: "Support for older apps", NetworkManager: "Wi-Fi and network", pipewire: "Sound", wireplumber: "Sound" }
const SIGNALS = { SIGSEGV: "It used memory that wasn’t its own", SIGABRT: "It stopped itself after an error", SIGBUS: "It couldn’t read something it needed", SIGFPE: "It did an impossible sum", SIGILL: "It asked for something this processor can’t do", SIGSYS: "It tried something it isn’t allowed to", SIGTRAP: "It stopped itself after an error" }
function called(program) { return NAMES[program] ?? (program ? program.charAt(0).toUpperCase() + program.slice(1) : "A program") }

function title(c) {
    const who = called(c.program)
    return ({ program: who + " crashed", service: who + " stopped working", memory: who + " was closed, because memory ran out", drive: c.what || "The drive had a problem", system: c.what || "The system had a problem", stop: "The laptop went off without shutting down" })[c.kind] ?? who
}
function why(c) {
    if (c.kind === "program") return SIGNALS[c.what] ?? ""
    if (c.kind === "stop") return "After a freeze, a power cut, or holding the power button."
    if (c.kind === "memory") return "Fewer apps at once helps."
    if (c.kind === "drive") return "If this happens more often, copy your files and replace the drive."
    return ""
}
// Everything a report holds, for copying into a message to whoever fixes it.
function whole(c, laptop) {
    return ["bmcOS crash report", title(c), "Program: " + (c.program || "none"), "What: " + (c.what || "nothing more is known"), "Kind: " + c.kind, "Version: " + c.version, "Times: " + c.times, laptop ? "Laptop: " + laptop : "", c.trace ? "Where it was:\n" + c.trace : ""].filter(x => x).join("\n")
}
