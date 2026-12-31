.pragma library
.import "hub.js" as Hub
// How messages and calls are worded and grouped. No screens here.

// Small marks to put on a message, drawn like the rest of bmcOS. The word is what travels.
const MARKS = [
    { id: "like", name: "Like", icon: "thumb" }, { id: "love", name: "Love", icon: "heart" }, { id: "laugh", name: "Funny", icon: "laugh" },
    { id: "done", name: "Done", icon: "check" }, { id: "look", name: "Looking at it", icon: "eye" }, { id: "ask", name: "Not sure", icon: "ask" }]
function markOf(id) { return MARKS.find(m => m.id === id) ?? null }

function first(name) { return (name || "").trim().split(/\s+/)[0] || "Your friend" }
function initials(name) { const w = (name || "").trim().split(/\s+/).filter(x => x); return w.length ? (w[0][0] + (w.length > 1 ? w[w.length - 1][0] : "")).toUpperCase() : "" }

function time(at, h24) { return Hub.clock(new Date(at), h24) }
function newDay(item, before) { return !before || !before.at || Hub.midnight(item.at) !== Hub.midnight(before.at) }
// The same person again, soon after: the bubbles sit together.
function joined(item, before) { return !!before && !!before.at && !newDay(item, before) && before.mine === item.mine && !before.call && !item.call && item.at - before.at < 5 * 60000 }

function span(s) { const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, two = n => ("0" + n).slice(-2); return h ? h + ":" + two(m) + ":" + two(Math.floor(s) % 60) : m + ":" + two(Math.floor(s) % 60) }
function callLine(i, name) {
    const what = i.video ? "Video call" : "Call"
    if (i.call === "talked") return what + ", " + (i.secs < 60 ? "less than a minute" : Hub.lengthText(i.secs))
    if (i.call === "declined") return i.mine ? first(name) + " couldn’t talk" : "You declined " + first(name) + "’s call"
    return i.mine ? first(name) + " didn’t answer" : "Missed call from " + first(name)
}
// One line about a message: for a notification, an answer above a bubble, or the search.
function brief(i) {
    if (!i || !i.id) return "A message that isn’t here"
    if (i.gone) return "A deleted message"
    if (i.text) return i.text.replace(/\s+/g, " ").slice(0, 200)
    if (i.card) return i.card.name
    const n = (i.files ?? []).length
    return n === 1 ? i.files[0].name : n ? n + " files" : ""
}
function sent(i, have, read) { return i.old ? "" : i.seq <= read ? "Read" : i.seq <= have ? "Delivered" : "Waiting for the other laptop" }

function ended(why, mine, talked, name) {
    const who = first(name)
    if (talked) return why === "lost" ? "The connection to " + who + " was lost." : ""
    if (why === "busy") return who + " is on another call."
    if (why === "declined") return mine ? who + " can’t talk right now." : ""
    if (why === "missed") return mine ? who + " didn’t answer." : ""
    if (why === "lost" || why === "left") return mine ? who + " can’t be reached right now." : ""
    return ""
}
function fileKind(name) {
    const e = (name.split(".").pop() || "").toLowerCase()
    return ["png", "jpg", "jpeg", "webp", "gif", "svg", "bmp", "heic"].includes(e) ? "picture" : ["mp4", "mov", "mkv", "webm", "avi", "m4v"].includes(e) ? "video"
        : ["mp3", "wav", "flac", "m4a", "ogg", "opus", "aac"].includes(e) ? "sound" : ["zip", "7z", "rar", "gz", "xz", "tar"].includes(e) ? "zip"
        : e === "pdf" ? "pdf" : ["exe", "msi"].includes(e) ? "program" : ["txt", "md", "json", "csv", "srt"].includes(e) ? "text" : "other"
}
// What each BMC+ item is, for the little card in a message.
const CARDS = { shows: { icon: "film", kind: "Show" }, scripts: { icon: "script", kind: "Script" }, places: { icon: "place", kind: "Location" }, live: { icon: "live", kind: "Live" }, news: { icon: "news", kind: "News" }, episode: { icon: "play", kind: "Video" } }
// Parts of a message that are web addresses: [{ text, link }]
function pieces(text) {
    const out = []; let at = 0
    const find = /\bhttps?:\/\/[^\s<>"]+[^\s<>".,;:!?)\]}']/g
    for (let m = find.exec(text); m; m = find.exec(text)) {
        if (m.index > at) out.push({ text: text.slice(at, m.index), link: "" })
        out.push({ text: m[0], link: m[0] }); at = m.index + m[0].length
    }
    if (at < text.length) out.push({ text: text.slice(at), link: "" })
    return out
}
function safe(t) { return t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;") }
// The message as markup of our own making: everything that was written is escaped first.
function rich(text, color) { return pieces(text).map(p => p.link ? "<a href=\"" + safe(p.link) + "\" style=\"color:" + color + "\">" + safe(p.text) + "</a>" : safe(p.text).replace(/\n/g, "<br>")).join("") }
