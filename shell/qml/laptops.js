.pragma library
// How a lost laptop is worded in BMC Hub. No screens and no network here.

// {text, tone, about}: tone is good, wait, live or off. `ago` turns a time into words.
function status(l, now, ago) {
    const seen = l.last_seen ? now - new Date(l.last_seen).getTime() : Infinity
    const last = l.last_seen ? "Last online " + ago(l.last_seen) : "Not online yet"
    if (l.state === "lock") return l.did === "locked" ? { tone: "live", text: "Locked", about: last + "." }
                                                      : { tone: "wait", text: "Waiting to lock", about: last + ". It locks when it’s next on and online." }
    if (l.state === "erase") {
        if (l.did === "erased") return { tone: "off", text: "Erased", about: "Erased " + ago(l.did_at) + ". Its files can’t be read anymore." }
        if (l.did === "erasing") return { tone: "live", text: "Erasing", about: "It started " + ago(l.did_at) + "." }
        if (l.did === "failed") return { tone: "live", text: "Not erased yet", about: "Its drive didn’t cooperate. It keeps trying." }
        return { tone: "wait", text: "Waiting to erase", about: last + ". It erases when it’s next on and online." }
    }
    return seen < 180000 ? { tone: "good", text: "Online", about: "" } : { tone: "off", text: last, about: "" }
}
// What can be done with it now, the likeliest first.
function choices(l, here) {
    if (l.state === "erase") return l.did === "erased" ? ["forget"] : l.did === "erasing" ? [] : ["unlock"]
    const erase = here ? [] : ["erase"]      // the one being used is erased from its recovery screen
    return l.state === "lock" ? ["unlock", "lock"].concat(erase) : ["lock"].concat(erase, ["name"])
}
function button(what, l) {
    return { lock: l.state === "lock" ? "Change the message" : "Lock", erase: "Erase", unlock: l.state === "erase" ? "Call it off" : "Unlock", name: "Rename", forget: "Take off the list" }[what]
}
// Whether the typed name is this laptop's. Keyboards type a straight apostrophe; names often have a curly one.
function isName(typed, name) { const plain = t => t.trim().toLowerCase().replace(/[’‘]/g, "'"); return plain(typed) !== "" && plain(typed) === plain(name) }
