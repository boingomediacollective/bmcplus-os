.pragma library
// BMC Hub's thinking: what needs doing, what is coming up, and how things are worded. No screens and no network here.

const DAY = 86400000
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

function many(n, one, more) { return n + " " + (n === 1 ? one : more || one + "s") }

function sizeText(b) {
    return b >= 1073741824 ? (b / 1073741824).toFixed(1) + " GB" : b >= 1048576 ? Math.round(b / 1048576) + " MB" : Math.max(1, Math.round(b / 1024)) + " KB"
}
function lengthText(s) {
    if (!s) return ""
    if (s < 60) return s + " sec"
    const m = Math.round(s / 60)
    return m < 60 ? m + " min" : Math.floor(m / 60) + " hr" + (m % 60 ? " " + m % 60 + " min" : "")
}
function clock(d, h24) {
    const h = d.getHours(), m = ("0" + d.getMinutes()).slice(-2)
    return h24 ? ("0" + h).slice(-2) + ":" + m : (h % 12 || 12) + ":" + m + (h < 12 ? " AM" : " PM")
}
function midnight(t) { const d = new Date(t); d.setHours(0, 0, 0, 0); return d.getTime() }
// Whole calendar days from now, so clock changes don't matter.
function daysAway(t, now) { return Math.round((midnight(t) - midnight(now)) / DAY) }
function dateText(t, now) {
    const d = new Date(t), away = daysAway(t, now)
    if (away === 0) return "Today"
    if (away === 1) return "Tomorrow"
    if (away === -1) return "Yesterday"
    return MONTHS[d.getMonth()] + " " + d.getDate() + (d.getFullYear() === new Date(now).getFullYear() ? "" : ", " + d.getFullYear())
}
// The same words in the middle of a sentence.
function low(text) { return text.replace(/^(Today|Tonight|Tomorrow|Yesterday)/, w => w.toLowerCase()) }
function when(t, now, h24) {
    const d = new Date(t), away = daysAway(t, now), at = clock(d, h24)
    if (away === 0) return (d.getHours() >= 17 ? "Tonight, " : "Today, ") + at
    return (away > 1 && away < 7 ? DAYS[d.getDay()] : dateText(t, now)) + ", " + at
}
function ago(t, now) {
    const s = Math.max(0, (now - new Date(t).getTime()) / 1000)
    if (s < 60) return "just now"
    if (s < 3600) return many(Math.floor(s / 60), "minute") + " ago"
    if (s < 86400 && daysAway(t, now) === 0) return many(Math.floor(s / 3600), "hour") + " ago"
    return dateText(t, now)
}

function slug(name) { return String(name).toLowerCase().replace(/[^a-z0-9]+/g, "-") }
function kindOf(series) { return series.section === "Movies" || series.section === "Skits" ? series.section : "Shows" }
function oneVideo(series) { return kindOf(series) !== "Shows" }
function word(series) { return { Shows: "Series", Movies: "Movie", Skits: "Skit" }[kindOf(series)] }
function episodesOf(episodes, id) { return episodes.filter(e => e.series_id === id).sort((a, b) => a.number - b.number) }
function titleOf(file) { return String(file).split("/").pop().replace(/\.[^.]+$/, "").replace(/_+/g, " ").trim() }

// Only web links are ever opened, so a pasted "javascript:" or "file:" link can't run.
function webLink(text) { const t = String(text || "").trim(); return /^https?:\/\/[^\s"'<>\\]+$/i.test(t) ? t : "" }
function mapLink(place) { return webLink(place.maps_url) || "https://www.google.com/maps/search/?api=1&query=" + encodeURIComponent(place.address) }
// Pictures come from BMC's own places or another secure site, never from this laptop.
function picture(url, site) {
    const u = String(url || "")
    return /^\/(?!\/)/.test(u) ? site + u : /^https:\/\//i.test(u) || (site && u.startsWith(site.replace(/^(http:\/\/127\.0\.0\.1:\d+).*/, "$1/"))) ? u : ""
}
function pageOf(series, episodes, site) {
    const live = series.published && episodes.some(e => e.series_id === series.id && e.published)
    return live || series.coming_soon ? site + "/#/" + { Shows: "series", Movies: "movie", Skits: "skit" }[kindOf(series)] + "/" + slug(series.name) : ""
}

// {text, tone}: tone is good, wait or off.
function status(series, episodes, now, h24) {
    const waiting = !series.published && series.publish_at && new Date(series.publish_at).getTime() > now
    if (series.coming_soon) return { text: "Coming soon", tone: "wait" }
    if (waiting) return { text: when(series.publish_at, now, h24), tone: "wait" }
    if (!series.published && !(series.publish_at && new Date(series.publish_at).getTime() <= now)) return { text: "Hidden", tone: "off" }
    return episodes.some(e => e.series_id === series.id && e.published) ? { text: "Published", tone: "good" } : { text: oneVideo(series) ? "Needs its video" : "Needs an episode", tone: "wait" }
}

function premiereEnd(p) { return p.ended_at ? new Date(p.ended_at).getTime() : new Date(p.starts_at).getTime() + (p.duration_seconds ? p.duration_seconds * 1000 : p.duration_minutes * 60000) }
function videoName(id, series, episodes) {
    const e = episodes.find(x => x.id === id), s = e && series.find(x => x.id === e.series_id)
    return !e ? "A removed video" : s && s.name !== e.name ? s.name + ": " + e.name : e.name
}
// Lives and premieres that are on now or ahead, soonest first. A live nobody ended stays listed for a day.
function coming(d, now) {
    const out = []
    for (const s of d.streams) if (!s.ended && (s.is_live || !s.starts_at || new Date(s.starts_at).getTime() > now - DAY))
        out.push({ id: s.id, kind: "Live", name: s.name, at: s.starts_at ? new Date(s.starts_at).getTime() : 0, on: s.is_live, draft: s.published === false, row: s })
    for (const p of d.premieres) if (premiereEnd(p) > now) {
        const at = new Date(p.starts_at).getTime()
        out.push({ id: p.title_id, kind: "Premiere", name: videoName(p.title_id, d.series, d.episodes), at: at, on: at <= now, draft: false, row: p })
    }
    const order = x => x.on ? -1 : x.at || Infinity
    return out.sort((a, b) => order(a) === order(b) ? 0 : order(a) - order(b))
}

// Everything that wants a look, most urgent first. page and id say where it is fixed.
function todo(d, now, h24) {
    const now_ = [], soon = [], later = []
    for (const u of d.uploads) if (u.state === "failed") now_.push({ text: u.name + " didn’t upload", why: u.error, page: "uploads" })
    for (const c of coming(d, now)) {
        if (c.kind !== "Live") continue
        if (c.on) now_.push({ text: c.name + " is on air", why: "End it when you’re done", page: "live" })
        else if (c.at && c.at <= now) soon.push({ text: c.name + " should have started", why: "Go live, move it or delete it", page: "live", id: c.id, form: "stream" })
        else if (c.at && c.at < now + 2 * DAY) {
            if (c.draft) soon.push({ text: c.name + " is still hidden", why: "It starts " + low(when(c.at, now, h24)), page: "live", id: c.id, form: "stream" })
            else if (!c.row.background_url) soon.push({ text: c.name + " has no cover picture", why: "It starts " + low(when(c.at, now, h24)), page: "live", id: c.id, form: "stream" })
        }
    }
    for (const s of d.series) {
        const own = episodesOf(d.episodes, s.id)
        if (s.published && !s.coming_soon && !own.some(e => e.published)) soon.push({ text: s.name + " isn’t on the site yet", why: oneVideo(s) ? "Add its video and publish it" : "Publish an episode in it", page: "shows", id: s.id })
        for (const e of own) {
            const name = oneVideo(s) || s.name === e.name ? s.name : s.name + ": " + e.name
            if (!e.video_key) later.push({ text: name + " has no video", why: "Upload one and add it", page: "shows", id: s.id, episode: e.id, form: "episode" })
            else if (d.videos && !d.videos.some(v => v.name === e.video_key)) soon.push({ text: name + " points to a video that’s gone", why: "Pick another video", page: "shows", id: s.id, episode: e.id, form: "episode" })
            else if (!e.thumbnail_url) later.push({ text: name + " has no thumbnail", why: "Add a picture", page: "shows", id: s.id, episode: e.id, form: "episode" })
        }
        if (!s.cover_url && !s.backdrop_url) later.push({ text: s.name + " has no cover picture", why: "Add a poster", page: "shows", id: s.id, form: "title" })
    }
    const loose = unused(d)
    if (loose.length) later.push({ text: loose.length === 1 ? titleOf(loose[0].name) + " isn’t in a show yet" : loose.length + " videos aren’t in a show yet", why: "Add " + (loose.length === 1 ? "it" : "them") + " to a show", page: "uploads" })
    return now_.concat(soon, later)
}
function unused(d) { return (d.videos || []).filter(v => !v.locked && !d.episodes.some(e => e.video_key === v.name) && !d.series.some(s => s.trailer_key === v.name)) }

// Most watched first: {name, viewers, finished (0 to 1), hours}
function watched(rows, series, episodes) {
    return rows.filter(r => episodes.some(e => e.id === r.episode_id)).map(r => ({ name: videoName(r.episode_id, series, episodes), viewers: r.viewers, finished: r.viewers ? r.finished / r.viewers : 0, hours: r.seconds / 3600 }))
        .sort((a, b) => b.viewers - a.viewers || b.hours - a.hours)
}
// The site has counted views per day since this day.
const COUNTED_SINCE = "2026-12-29"
function dayKey(t) { const d = new Date(t); return d.getFullYear() + "-" + ("0" + (d.getMonth() + 1)).slice(-2) + "-" + ("0" + d.getDate()).slice(-2) }
// The last 7 days, oldest first: {day, name, views}. views is null for days from before the counting.
function week(rows, now) {
    const sums = {}, out = []
    for (const r of rows) sums[r.day] = (sums[r.day] || 0) + r.views
    for (let i = 6; i >= 0; i--) {
        const d = new Date(now); d.setHours(12, 0, 0, 0); d.setDate(d.getDate() - i)
        const day = dayKey(d)
        out.push({ day: day, name: i ? DAYS[d.getDay()] : "Today", views: day < COUNTED_SINCE ? null : sums[day] || 0 })
    }
    return out
}
function weekSide(week) {
    const blank = week.some(d => d.views === null)
    return blank ? "Counting since Dec 29" : many(week.reduce((n, d) => n + d.views, 0), "view") + " in the last 7 days"
}
// The top of the chart: a round number at or above the highest day.
function roof(n) { if (n <= 4) return 4; const p = Math.pow(10, Math.floor(Math.log10(n))); return [1, 1.5, 2, 3, 4, 5, 6, 8, 10].map(m => m * p).find(m => m >= n) }
function change(row) {
    const what = { series: "title", episodes: "episode", streams: "live", studios: "company", accounts: "account", locations: "location" }[row.kind] || row.kind
    return { insert: "Added", update: "Changed", delete: "Deleted" }[row.action] ? { insert: "Added", update: "Changed", delete: "Deleted" }[row.action] + " " + what + (row.name ? ": " + row.name : "") : row.action + " " + what
}

// Moves one item and gives back the new order. Never changes the list it was given.
function moved(list, from, to) { const n = list.slice(); if (from < 0 || from >= n.length) return n; n.splice(Math.max(0, Math.min(n.length - 1, to)), 0, n.splice(from, 1)[0]); return n }
// Episode numbers after a move: a number can only be used once, so all of them step aside first.
function renumber(ordered) {
    const numbers = ordered.map(e => e.number).sort((a, b) => a - b)
    const changed = ordered.map((e, i) => ({ id: e.id, number: numbers[i], was: e.number })).filter(c => c.number !== c.was)
    return changed.map((c, i) => ({ id: c.id, number: 100000 + i })).concat(changed.map(c => ({ id: c.id, number: c.number })))
}

// Time left on an upload from {t, done} samples, or nothing while it is too early to say.
function timeLeft(samples, done, size) {
    if (samples.length < 2) return ""
    const a = samples[0], b = samples[samples.length - 1], speed = (b.done - a.done) / Math.max(1, b.t - a.t)
    if (b.t - a.t < 3000 || speed <= 0) return ""
    const s = (size - done) / speed / 1000
    return s < 60 ? "less than a minute left" : "about " + (s < 3600 ? many(Math.round(s / 60), "minute") : many(Math.round(s / 360) / 10, "hour")) + " left"
}

const COMPANIES = [{ id: "BMC", name: "BMC Production" }, { id: "YouthOutsideFilms", name: "YouthOutside" }]
function company(id) { return (COMPANIES.find(c => c.id === id) || COMPANIES[0]).name }
const PLACES = ["Park", "Building", "School", "Court", "Street", "Home", "Store", "Restaurant", "Rooftop", "Studio", "Warehouse", "Airbnb", "Other"]
const RATINGS = ["NR", "G", "PG", "PG-13", "TV-Y", "TV-G", "TV-PG", "TV-14", "TV-MA", "R"]
const LABELS = ["Sports", "Culture", "Comedy", "Drama", "Documentary", "Music", "Lifestyle", "Reality", "Action", "Horror", "Animation", "Education", "Interview", "Behind the Scenes", "Gaming", "Skit", "Podcast", "Fashion", "Food", "Travel", "Community", "Youth", "Short Film", "Live"]

function matches(query, words) {
    const text = words.join(" ").toLowerCase()
    return String(query).trim().toLowerCase().split(/\s+/).every(w => text.includes(w))
}

// The dashboard: which cards are on, their order, and whether each is wide. A card with a `file` is that file (a Column, with `property var app` and maybe `property string side`). Kept as "id:wide" words.
const CARDS = [
    { id: "todo", name: "Needs doing", wide: true }, { id: "views", name: "Views", wide: true }, { id: "watch", name: "Most watched", wide: false },
    { id: "coming", name: "Coming up", wide: false }, { id: "titles", name: "Shows and movies", wide: true },
    { id: "uploads", name: "Uploads", wide: false }, { id: "live", name: "Live now", wide: false },
    { id: "scripts", name: "Newest scripts", wide: false }, { id: "places", name: "Newest locations", wide: false },
    { id: "log", name: "Latest changes", wide: false }]
const FIRST_CARDS = ["todo:wide", "views:wide", "watch:half", "coming:half", "titles:wide"]
function cards(saved) {
    const seen = {}
    return saved.map(w => String(w).split(":")).map(p => { const c = CARDS.find(x => x.id === p[0]); return c && !seen[c.id] ? (seen[c.id] = { id: c.id, name: c.name, file: c.file || "", wide: p[1] === "wide" }) : null }).filter(c => c)
}
function keep(list) { return list.map(c => c.id + ":" + (c.wide ? "wide" : "half")) }
// Every page in the sidebar. A page is a file with `property var app`, which is HubApp: app.go(id), app.edit(...),
// app.confirm(title, body, yes, then), app.browse(url), app.narrow. Say things with HubData.said(text, bad, undo).
// To add one, add a line here and its file; `group` is where it stands. badge(data) may return a number, or -1 for a red dot.
const GROUPS = { "": "", site: "bmcplus.tv", make: "Production", team: "Team" }
const PAGES = [
    { id: "home", group: "", name: "Overview", icon: "home", file: "HubHome.qml" },
    { id: "shows", group: "site", name: "Shows", icon: "film", file: "HubShows.qml" },
    { id: "uploads", group: "site", name: "Uploads", icon: "upload", file: "HubUploads.qml", badge: d => d.uploads.filter(u => u.state !== "done").length },
    { id: "live", group: "site", name: "Live", icon: "live", file: "HubLive.qml", badge: d => d.onAir.length ? -1 : 0 },
    { id: "scripts", group: "make", name: "Scripts", icon: "script", file: "HubScripts.qml" },
    { id: "places", group: "make", name: "Locations", icon: "place", file: "HubPlaces.qml" }]
