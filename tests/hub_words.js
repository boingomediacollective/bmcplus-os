// Checks for hub.js, run by test_hub.cpp. Ends in "" when everything holds.
(function () {
    const wrong = []
    const same = (a, b, what) => { a = JSON.stringify(a); b = JSON.stringify(b); if (a !== b) wrong.push(what + ": got " + a + ", wanted " + b) }
    const now = new Date(2026, 11, 29, 16, 0).getTime(), at = (d, h, m) => new Date(2026, 11, d, h, m || 0).toISOString()

    same(when(at(29, 19), now, false), "Tonight, 7:00 PM", "tonight")
    same(when(at(29, 0, 5), now, false), "Today, 12:05 AM", "midnight")
    same(when(at(30, 9), now, true), "Tomorrow, 09:00", "24 hour clock")
    same(when(new Date(2027, 0, 20, 12).toISOString(), now, false), "Jan 20, 2027, 12:00 PM", "next year")
    same(ago(at(29, 14), now), "2 hours ago", "hours ago")
    same(ago(at(28, 23), now), "Yesterday", "yesterday")
    same([sizeText(1), sizeText(5e6), sizeText(3 * 1073741824)], ["1 KB", "5 MB", "3.0 GB"], "sizes")
    same([lengthText(0), lengthText(59), lengthText(660), lengthText(5400)], ["", "59 sec", "11 min", "1 hr 30 min"], "lengths")

    same([webLink("javascript:alert(1)"), webLink("file:///etc/passwd"), webLink(" https://a.b/c ")], ["", "", "https://a.b/c"], "only web links")
    same(mapLink({ maps_url: null, address: "1 Main St & 2nd" }), "https://www.google.com/maps/search/?api=1&query=1%20Main%20St%20%26%202nd", "map search")
    same([picture("/art/a.jpg", "https://s"), picture("//evil/x", "https://s"), picture("file:///x", "https://s"), picture(null, "https://s")], ["https://s/art/a.jpg", "", "", ""], "pictures")

    const series = [
        { id: "s1", name: "The Beginning", section: "Shows", published: true, cover_url: "x" },
        { id: "s2", name: "Ghetto Classroom", section: "Movies", published: true, cover_url: "x" },
        { id: "s3", name: "Empty", section: "Shows", published: true, cover_url: null, backdrop_url: null },
        { id: "s4", name: "Later", section: "Shows", published: false, publish_at: at(31, 12), cover_url: "x" }]
    const episodes = [
        { id: "e2", series_id: "s1", number: 2, name: "The Awakening", published: true, video_key: "a/2.mp4", thumbnail_url: "t" },
        { id: "e1", series_id: "s1", number: 1, name: "What's Up", published: false, video_key: null },
        { id: "m1", series_id: "s2", number: 1, name: "Ghetto Classroom", published: true, video_key: "gone.mov", thumbnail_url: null }]
    const videos = [{ name: "a/2.mp4" }, { name: "Uploads/new_one.mp4" }, { name: "built.mp4", locked: true }]
    const streams = [
        { id: "l1", name: "Old", ended: true, starts_at: at(20, 1) }, { id: "l2", name: "Tonight's show", is_live: false, ended: false, published: true, starts_at: at(29, 19), background_url: null },
        { id: "l3", name: "Someday", is_live: false, ended: false, published: true, starts_at: null }, { id: "l4", name: "Now", is_live: true, ended: false, published: true, starts_at: at(29, 15) }]
    const premieres = [{ title_id: "e2", starts_at: at(30, 12), duration_minutes: 10 }, { title_id: "m1", starts_at: at(1, 12), duration_minutes: 10 }]
    const d = { series: series, episodes: episodes, videos: videos, streams: streams, premieres: premieres, uploads: [{ name: "x.mp4", state: "failed", error: "No" }] }

    same(coming(d, now).map(c => c.id), ["l4", "l2", "e2", "l3"], "coming up, in order")
    const list = todo(d, now, false)
    same(list.slice(0, 3).map(t => t.text), ["x.mp4 didn’t upload", "Now is on air", "Tonight's show has no cover picture"], "most urgent first")
    same(list.map(t => t.text).includes("Empty isn’t on the site yet"), true, "empty show")
    same(list.filter(t => t.text === "Ghetto Classroom points to a video that’s gone").length, 1, "missing file")
    same(list.filter(t => t.text === "The Beginning: What's Up has no video").length, 1, "no video")
    same(list[list.length - 1].text, "new one isn’t in a show yet", "unused video")
    same(todo(Object.assign({}, d, { videos: null }), now, false).some(t => /gone|isn’t in a show/.test(t.text)), false, "says nothing about files before they are known")
    same(todo({ series: [], episodes: [], videos: [], streams: [], premieres: [], uploads: [] }, now, false), [], "nothing to do")
    same(status(series[0], episodes, now).text, "Published", "published")
    same(status(series[2], episodes, now).text, "Needs an episode", "needs an episode")
    same(status(series[3], episodes, now, false), { text: "Thu, 12:00 PM", tone: "wait" }, "scheduled")
    same([pageOf(series[1], episodes, "https://s"), pageOf(series[3], episodes, "https://s")], ["https://s/#/movie/ghetto-classroom", ""], "page address")

    same(moved(["a", "b", "c"], 0, 2), ["b", "c", "a"], "move down")
    same(moved(["a", "b", "c"], 2, -4), ["c", "a", "b"], "move past the start")
    const steps = renumber([episodes[0], episodes[1]]), numbers = { e1: 1, e2: 2 }
    let clash = false
    for (const s of steps) { if (Object.keys(numbers).some(k => k !== s.id && numbers[k] === s.number)) clash = true; numbers[s.id] = s.number }
    same([clash, numbers.e2, numbers.e1], [false, 1, 2], "episode numbers never clash")

    same(cards(["todo:wide", "nope:half", "todo:half", "log:half"]).map(c => c.id + c.wide), ["todotrue", "logfalse"], "saved cards")
    same(keep(cards(FIRST_CARDS)), FIRST_CARDS, "cards survive saving")
    same(cards(FIRST_CARDS)[0].id, "todo", "starts with what needs doing")
    same(timeLeft([{ t: 0, done: 0 }, { t: 10000, done: 1000 }], 1000, 31000), "about 5 minutes left", "time left")
    same(timeLeft([{ t: 0, done: 5 }, { t: 9000, done: 5 }], 5, 10), "", "stuck")
    same(watched([{ episode_id: "e2", viewers: 4, finished: 1, seconds: 3600 }, { episode_id: "zzz", viewers: 9, finished: 9, seconds: 1 }], series, episodes), [{ name: "The Beginning: The Awakening", viewers: 4, finished: .25, hours: 1 }], "watched")
    same([matches("roof bk", ["Rooftop", "BK studio"]), matches("", ["x"]), matches("zz", ["x"])], [true, true, false], "search")
    const jan = new Date(2027, 0, 1, 20).getTime()
    const seven = week([{ day: "2026-12-30", views: 2 }, { day: "2026-12-30", views: 3 }, { day: "2027-01-01", views: 7 }], jan)
    same(seven.map(d => d.views), [null, null, null, 0, 5, 0, 7], "views per day, blank before the counting")
    same([seven[0].name, seven[6].name, weekSide(seven)], ["Sat", "Today", "Counting since Dec 29"], "days of the week")
    same(weekSide(week([{ day: "2027-01-10", views: 1 }], new Date(2027, 0, 10, 3).getTime())), "1 view in the last 7 days", "views in a full week")
    same([0, 4, 7, 11, 128, 1000].map(roof), [4, 4, 8, 15, 150, 1000], "top of the chart")
    const own = [{ id: "a", name: "A", section: "Shows", sort_order: 2, featured: true }, { id: "b", name: "B", section: "Podcasts", studio_id: "y", sort_order: 1, trailer_key: "t.mp4" }, { id: "c", name: "C", section: "Movies", featured: false }]
    same(slides(own).map(s => s.id), ["b", "a"], "banner in the site's order")
    same(bannerChanges(own, slides(own)).map(c => c.id + c.values.hero_order), ["a1", "b0"], "first publish writes the order down")
    const set = own.map((s, i) => Object.assign({}, s, { hero_order: [1, 0, null][i] }))
    same(bannerChanges(set, slides(set)), [], "an unchanged banner writes nothing")
    same(bannerChanges(set, slides(set).slice(1)).map(c => [c.id, c.values.featured]), [["a", true], ["b", false]], "taking one off")
    const records = [{ key: "custom:1", title: "Mine", position: 1, series_ids: ["a"] }, { key: "tab:bmc", title: "Ours", position: 0 }]
    same(homeRows([{ id: "y", name: "Y" }], own, records).map(r => r.key), ["custom:1", "auto:soon", "auto:bmc:Shows", "auto:bmc:Movies", "auto:y:Podcasts", "auto:y:@trailers"], "home rows")
    same([tabLabel(records, ""), tabLabel([], ""), tabLabel([], "y")], ["Ours", "Originals", ""], "Discover tabs")
    same(rowRecord(homeRows([], own, records)[0]), { key: "custom:1", title: "Mine", mark: "", logo_url: null, series_ids: ["a"], position: 1, hidden: false, shape: "" }, "a row keeps what it had")
    same(topViews([{ day: "2027-01-01", episode_id: "x", views: 2 }, { day: "2026-12-31", episode_id: "y", views: 5 }, { day: "2026-11-01", episode_id: "x", views: 99 }], 7, jan), [{ id: "y", views: 5 }, { id: "x", views: 2 }], "most views")
    same(week([], jan, 30).length, 30, "a month of views")
    same([realDay("2026-02-29"), realDay("2028-02-29"), realDay("2026-1-1")], [false, true, false], "real days")
    same(csv([{ a: "=1+1", b: 'say "hi", ok', c: null, d: -5, e: ["x"] }]), 'a,b,c,d,e\r\n\'=1+1,"say ""hi"", ok",,-5,"[""x""]"\r\n', "spreadsheet")
    return wrong.join("\n")
})()
