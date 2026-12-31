pragma Singleton
import QtQuick
import BMC.System
import "hub.js" as Words

// What BMC Hub knows about bmcplus.tv, and every change it can make. It outlives the window, so uploads and what
// happens after them carry on when BMC Hub is closed.
QtObject {
    id: d
    property var series: []
    property var episodes: []
    property var streams: []
    property var premieres: []
    property var scripts: []
    property var places: []
    property var videos: null          // null until the site has answered
    property var binned: []
    property var watched: []
    property var daily: []             // views per title per day, the last 31 days
    property var studios: []
    property var rows: []              // the site's Home rows, as saved
    property var news: []
    property var accounts: null        // read when the Accounts page opens
    property var laptops: null         // the founders' own bmcOS laptops; null until BMC+ has answered
    property string laptopsProblem
    property var health: null          // what each laptop last said about itself; null until BMC+ has answered
    property var crashes: null
    property string healthProblem
    property var banner: null          // an unpublished change to the banner; null when there is none
    property var log: []
    property var totals: ({ accounts: 0, watched_this_week: 0 })
    property var next: ({ name: "BMC Live", description: "", background_url: null })   // what the next live is called
    property var links: ({})           // private pictures -> addresses that work for an hour
    property real linked: 0
    property bool ready: false
    property bool asking: false
    property string problem
    property real now: Date.now()
    property var plans: ({})           // upload id -> what to do with the video once it is there
    property var samples: []
    property string sending
    property string streamKey          // only while the laptop is on; OBS keeps its own copy
    readonly property var uploads: Hub.uploads
    readonly property var coming: Words.coming(d, now)
    // Titles and videos that publish themselves later: [{id, kind, name, at}]
    readonly property var releases: Words.releases(d, now)
    readonly property var todo: ready ? Words.todo(d, now, Shell.clock24) : []
    readonly property var onAir: streams.filter(s => s.is_live && !s.ended)

    // Said at the bottom of the window. undo is a function, or nothing.
    signal said(string text, bool bad, var undo)

    property Timer minute: Timer { interval: 30000; repeat: true; running: Session.signedIn; onTriggered: d.now = Date.now() }
    property Connections who: Connections {
        target: Session
        function onChanged() { if (!Session.signedIn) d.clear(); else if (!d.ready) d.load() }
    }
    property Connections files: Connections {
        target: Hub
        function onUploaded(id, name) { d.landed(id, name) }
        function onUploadFailed(id) { const u = d.uploads.find(x => x.id === id); Shell.notify("hub", "Upload stopped", u ? u.name + ": " + u.error : "") }
        function onUploadsChanged() {
            const u = d.uploads.find(x => x.state === "sending")
            if (!u) { d.samples = []; d.sending = ""; return }
            const t = Date.now(), kept = d.sending === u.id ? d.samples.filter(s => t - s.t < 30000) : []
            d.sending = u.id
            if (!kept.length || t - kept[kept.length - 1].t > 900) kept.push({ t: t, done: u.done })
            d.samples = kept
        }
    }
    function clear() {
        series = []; episodes = []; streams = []; premieres = []; scripts = []; places = []; videos = null; binned = []; watched = []; daily = []; log = []; studios = []; rows = []; news = []; accounts = null; laptops = null; health = null; crashes = null; banner = null
        links = ({}); linked = 0; plans = ({}); streamKey = ""; ready = false; asking = false; problem = ""; waiting = 0
    }

    // ---- Asking ----
    function ask(method, path, body, done, prefer) {
        Hub.ask(method, path, body === undefined || body === null ? "" : JSON.stringify(body), (bad, text) => {
            let data = null
            if (!bad && text) try { data = JSON.parse(text) } catch (e) { bad = "bmcplus.tv answered in a way this version doesn’t know." }
            done(bad, data)
        }, prefer ?? (method === "GET" ? "" : "return=representation"))
    }
    property int waiting: 0
    function load() {
        if (!Session.signedIn || waiting > 0) return
        asking = true; now = Date.now(); loadLaptops(); loadHealth()
        let bad = ""
        const parts = [
            ["rest/v1/series?select=*&order=sort_order,created_at", v => series = v], ["rest/v1/episodes?select=*&order=number", v => episodes = v],
            ["rest/v1/streams?select=*&order=starts_at.desc.nullsfirst&limit=60", v => streams = v], ["rest/v1/premieres?select=*&order=starts_at.desc&limit=60", v => premieres = v],
            ["rest/v1/scripts?select=*&order=created_at.desc", v => scripts = v], ["rest/v1/locations?select=*&order=created_at.desc", v => places = v],
            ["rest/v1/live_defaults?select=name,description,background_url&id=eq.1", v => { if (v.length) next = v[0] }],
            ["rest/v1/admin_log?select=id,at,action,kind,name&order=id.desc&limit=40", v => log = v],
            ["rest/v1/studios?select=*&order=created_at", v => studios = v], ["rest/v1/home_rows?select=*&order=position", v => rows = v],
            ["rest/v1/announcements?select=*&order=created_at.desc", v => news = v],
            ["rest/v1/daily_views?select=day,episode_id,views&day=gte." + Words.dayKey(now - 30 * 86400000), v => daily = v],
            ["rest/v1/rpc/admin_watch_stats", v => watched = v], ["rest/v1/rpc/admin_account_stats", v => { if (v.length) totals = v[0] }],
            ["site:video/library", v => { videos = v.files; binned = v.trash }]]
        waiting = parts.length
        for (const [path, keep] of parts) ask("GET", path, null, (oops, v) => {
            if (oops) bad = oops; else keep(v)
            if (--waiting > 0) return
            asking = false; problem = bad
            if (!bad || series.length) ready = true
            sign(places.map(p => p.cover_path))
        })
    }
    function loadAccounts() {
        ask("POST", "rest/v1/rpc/admin_list_accounts", {}, (bad, list) => {
            if (bad) { if (!accounts) accounts = []; said(bad, true, null); return }
            ask("POST", "rest/v1/rpc/admin_staff_scopes", {}, (oops, scopes) => { accounts = list.map(a => Object.assign(a, { scope: (scopes ?? []).find(s => s.id === a.id)?.studio_scope ?? "" })) })
        })
    }
    // On its own, so trouble here never gets in the way of the site's pages.
    function loadLaptops() {
        ask("GET", "rest/v1/os_laptops?select=id,name,model,kind,version,last_seen,state,message,ordered_at,did,did_at&order=joined_at", null, (bad, v) => { laptopsProblem = bad; if (!bad) { laptops = v; now = Date.now() } })
    }
    // On its own too: the laptops can still be locked when their health can't be read.
    function loadHealth() {
        const said = bad => healthProblem = !bad ? "" : /schema cache|does not exist/.test(bad) ? "Health and crash reports aren’t turned on in BMC+ yet." : "Health and crash reports can’t be shown right now. " + bad
        ask("GET", "rest/v1/os_health?select=laptop,at,facts", null, (bad, v) => {
            said(bad); if (bad) return
            health = v
            ask("GET", "rest/v1/os_crashes?select=laptop,id,kind,program,what,trace,version,times,last_at,done_at&order=last_at.desc&limit=400", null, (oops, c) => { said(oops); if (!oops && JSON.stringify(c) !== JSON.stringify(crashes)) crashes = c })
        })
    }
    function studio(id) { return id === "bmc" || !id ? "BMC+" : studios.find(s => s.id === id)?.name ?? "" }
    function loadStreams() { ask("GET", "rest/v1/streams?select=*&order=starts_at.desc.nullsfirst&limit=60", null, (bad, v) => { if (!bad) { streams = v; now = Date.now() } }) }

    // Private pictures need a signed address, good for an hour.
    function sign(paths) {
        if (now - linked > 3000000) { links = ({}); linked = now }
        const want = paths.filter(p => p && !links[p])
        if (!want.length) return
        ask("POST", "storage/v1/object/sign/scouting", { expiresIn: 3600, paths: want }, (bad, rows) => {
            if (bad) return
            const all = Object.assign({}, links)
            for (const r of rows) if (r.path && r.signedURL) all[r.path] = Hub.api + "/storage/v1" + r.signedURL
            links = all
        })
    }
    function art(path) { return Hub.api + "/storage/v1/object/public/art/" + path }
    function picture(url) { return Words.picture(url, Hub.site) }

    // ---- Changing ----
    // The database quietly changes nothing for someone without the rights, so every change checks that a row came back.
    function change(method, path, body, done, prefer) {
        ask(method, path, body, (bad, rows) => done(bad || (Array.isArray(rows) && !rows.length ? "Nothing changed. It may be gone already." : ""), rows), prefer)
    }
    function put(table, id, values, done) {
        if (id) change("PATCH", "rest/v1/" + table + "?id=eq." + id, values, (bad, rows) => done(bad, rows?.[0]))
        else change("POST", "rest/v1/" + table, values, (bad, rows) => done(bad, rows?.[0]))
    }
    // One change, a word about it, and everything read again.
    function quick(table, id, values, words) { put(table, id, values, bad => { said(bad || words, !!bad, null); load() }) }
    // Several steps, one after another; stops at the first that fails.
    function chain(steps, done) { steps.length ? steps[0](bad => bad ? done(bad) : chain(steps.slice(1), done)) : done("") }

    // Deleted titles, episodes and lives can be put straight back, exactly as they were.
    function remove(table, row, name) {
        const inside = table === "series" ? episodes.filter(e => e.series_id === row.id) : []
        change("DELETE", "rest/v1/" + table + "?id=eq." + row.id, null, bad => {
            load()
            if (bad) { said(bad, true, null); return }
            said(name + " was deleted.", false, () => put(table, "", row, oops => {
                if (oops || !inside.length) { said(oops || name + " is back.", !!oops, null); load() }
                else ask("POST", "rest/v1/episodes", inside, worse => { said(worse || name + " is back.", !!worse, null); load() })
            }))
        })
    }
    function publish(s, on) {
        const own = Words.episodesOf(episodes, s.id)
        const steps = [done => put("series", s.id, on ? { published: true } : { published: false, publish_at: null, coming_soon: false }, done)]
        if (on && Words.oneVideo(s)) for (const e of own) steps.push(done => put("episodes", e.id, { published: true }, done))
        chain(steps, bad => { said(bad || s.name + (on ? " is published." : " is off the site. It stays here, hidden."), !!bad, null); load() })
    }
    function reorder(series_, from, to) {
        const own = Words.episodesOf(episodes, series_.id)
        chain(Words.renumber(Words.moved(own, from, to)).map(n => done => put("episodes", n.id, { number: n.number }, done)), bad => { if (bad) said(bad, true, null); load() })
    }

    // ---- Uploads ----
    // plan: { series, section, name, description, picture, after: keep | hidden | publish | premiere, at }
    function upload(files, plan) {
        const all = Object.assign({}, plans)
        for (const f of files) {
            const home = plan.series ? series.find(s => s.id === plan.series)?.name : plan.section ? plan.name : ""
            const id = Hub.upload(f, home || "Uploads")
            if (plan.after !== "keep") all[id] = Object.assign({ file: f, order: files.indexOf(f) }, plan, { name: plan.name || Words.titleOf(f) })
        }
        plans = all
    }
    function landed(id, key) {
        const p = plans[id]
        if (!p) { Shell.notify("hub", "Upload finished", Words.titleOf(key) + " is in your video library."); load(); return }
        const left = Object.assign({}, plans); delete left[id]; plans = left
        finish(p, key)
    }
    // Makes the uploaded video an episode, movie or skit. When a step fails the video is still in the library, and Try again carries on.
    function finish(p, key) {
        const steps = []
        if (p.seconds === undefined) steps.push(done => Hub.videoLength(p.file, s => { p.seconds = s; done("") }))
        if (!p.picture) steps.push(done => Hub.videoFrame(p.file, Math.max(0, (p.seconds || 0) * .2), f => { p.picture = f; done("") }))
        if (!p.shot) steps.push(done => p.picture ? Hub.storePicture("art", "", p.picture, 1920, 1920, false, (bad, path) => { if (!bad) p.shot = art(path); done("") }) : done(""))
        if (!p.series) steps.push(done => put("series", "", { name: p.name, section: p.section, category: p.section === "Skits" ? "Skit" : "Short Film", description: p.description ?? "", published: p.after !== "hidden", backdrop_url: p.shot ?? null }, (bad, row) => { if (row) p.series = row.id; done(bad) }))
        steps.push(done => ask("GET", "rest/v1/episodes?select=number&order=number.desc&limit=1&series_id=eq." + p.series, null, (bad, rows) => { p.number = (rows?.[0]?.number ?? 0) + 1; done(bad) }))
        steps.push(done => put("episodes", "", { series_id: p.series, number: p.number, name: p.name, description: p.description ?? "", video_key: key, duration_seconds: p.seconds || null, thumbnail_url: p.shot ?? null, published: p.after !== "hidden" }, (bad, row) => { if (row) p.episode = row.id; done(bad) }))
        if (p.after === "premiere") steps.push(done => premiere(p.episode, p.at, p.seconds, done))
        chain(steps, bad => {
            load()
            if (bad && !p.episode) Shell.notify("hub", "Video uploaded, but not added", p.name + ": " + bad, [{ name: "Try again", go: () => d.finish(p, key) }])
            else Shell.notify("hub", bad ? "Premiere not set" : p.after === "hidden" ? "Added, hidden for now" : p.after === "premiere" ? "Premiere set" : "Published on BMC+", bad ? p.name + ": " + bad : p.name)
        })
    }
    // A premiered video becomes public; the site itself holds it back until it starts.
    function premiere(id, at, seconds, done) {
        const e = episodes.find(x => x.id === id)
        const steps = [f => put("episodes", id, { published: true }, f)]
        if (e) steps.push(f => put("series", e.series_id, { published: true }, f))
        steps.push(f => change("POST", "rest/v1/premieres?on_conflict=title_id", { title_id: id, starts_at: new Date(at).toISOString(), duration_minutes: Math.max(1, Math.min(1440, Math.ceil((seconds || 7200) / 60))), duration_seconds: seconds || null, stream_path: "live", ended_at: null, updated_at: new Date().toISOString() }, f, "return=representation,resolution=merge-duplicates"))
        chain(steps, done)
    }
}
