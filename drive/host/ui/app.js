"use strict"
// Everything shown comes from the program as plain data and goes in as text, never as HTML:
// laptop names are typed on someone else's computer.
const $ = id => document.getElementById(id)
const say = (what, more) => window.ipc.postMessage(JSON.stringify({ do: what, ...more }))
let v, page = "home", person = "", lasting = false, sure = "", waiting = false, last = ""

function el(tag, set = {}, ...inside) {
  const e = document.createElement(tag)
  for (const [k, x] of Object.entries(set)) k in e ? e[k] = x : e.setAttribute(k, x)
  e.append(...inside.filter(x => x != null && x !== false))
  return e
}
const p = (text, cls = "") => el("p", { className: cls }, text)
const btn = (key, label, go, cls = "") => el("button", { className: cls, "data-key": key, onclick: go }, label)
// Asks once more in the same place before anything that can't be taken back.
const twice = (key, label, again, go, cls = "") => btn(key, sure === key ? again : label, () => { if (sure === key) { sure = ""; go() } else sure = key; draw() }, sure === key ? "sure" : cls)
const flip = (key, on, label, go) => el("button", { className: "switch", role: "switch", "aria-checked": String(on), "data-key": key, onclick: () => go(!on) }, el("span", {}, label), el("i"))
const size = n => n >= 1e12 ? (n / 1e12).toFixed(n < 1e13 ? 1 : 0).replace(".0", "") + " TB" : n >= 1e9 ? Math.round(n / 1e9) + " GB" : Math.round(n / 1e6) + " MB"
const names = l => l.length < 2 ? l.join("") : l.slice(0, -1).join(", ") + " and " + l.at(-1)
const count = (n, one) => n + " " + one + (n === 1 ? "" : "s")
function ago(t) {
  const m = Math.round((v.now - t) / 60000)
  return m < 2 ? "just now" : m < 60 ? count(m, "minute") + " ago" : m < 1440 ? count(Math.round(m / 60), "hour") + " ago" : count(Math.round(m / 1440), "day") + " ago"
}
function until(t) {
  const m = Math.max(1, Math.round((t - v.now) / 60000))
  return m < 120 ? count(m, "minute") : m < 2880 ? count(Math.round(m / 60), "hour") : count(Math.round(m / 1440), "day")
}
const go = to => { page = to; sure = ""; draw(); (document.querySelector("[data-first]") || document.querySelector("main button"))?.focus() }

const heads = {
  new: ["Share a drive", "Pick the external drive that both laptops will use."],
  on: ["The drive is shared", ""],
  paused: ["Sharing is paused", "You can unplug the drive now."],
  unplugged: ["Plug the drive in", "Sharing goes on by itself once it’s back."],
  filling: ["Filling the new drive", "Everything is being copied from the backup. Both laptops can use it when this is done."],
  stopped: ["Starting", "This takes a moment."],
}

function disks(list, pick, note) {
  return list.map(d => el("button", { className: "disk", "data-key": "disk" + d.path, onclick: () => pick(d) },
    el("span", {}, el("b", {}, d.name + " (" + d.path.slice(0, 2) + ")"), p(size(d.free) + " free of " + size(d.total) + (note?.(d) || ""), "quiet small"))))
}
const none = p("No other drive is plugged in. Plug one in and it shows up here.", "quiet gap")

const pages = {
  home() {
    if (v.state === "new") return chooseDrive()
    const out = []
    if (v.drive) {
      const used = v.drive.total - v.drive.free
      out.push(el("section", {},
        el("div", { className: "row" }, el("h2", {}, v.drive.name + " (" + v.drive.path.slice(0, 2) + ")"), btn("open", "Open folder", () => say("open_folder"))),
        el("meter", { min: 0, max: v.drive.total, high: v.drive.total * .92, optimum: 0, value: used, "aria-label": "Space used" }),
        p(size(v.drive.free) + " free of " + size(v.drive.total), "quiet small"),
        el("div", { className: "line gap" },
          v.state === "paused" ? btn("pause", "Share again", () => say("pause", { on: false }), "main") : btn("pause", "Safely remove", () => say("pause", { on: true })),
          v.state === "on" && twice("empty", "Empty shared trash", "Delete it all for good", () => say("empty_trash")))))
    } else if (v.state === "unplugged") {
      out.push(el("section", {}, p("If the drive broke or you have a new one, share that instead.", "quiet"), el("div", { className: "line gap" }, btn("new", "Use a different drive", () => go("drive")))))
    }
    out.push(el("section", {},
      el("div", { className: "row" }, el("h2", {}, "Laptops"), btn("link", "Link a laptop", () => { person = ""; lasting = false; go("link") }, v.laptops.length ? "" : "main")),
      ...(v.laptops.length ? v.laptops.map(l => el("div", { className: "row" },
        el("div", {}, p(l.laptop), p(v.people.includes(l.person) ? l.person + " is on now" : l.person + (l.seen ? ", last on " + ago(l.seen) : ", not used yet"), "quiet small")),
        v.people.includes(l.person) && el("i", { className: "dot" }),
        twice("un" + l.id, "Unlink", "Unlink it", () => say("unlink", { id: l.id }), "bare")))
        : [p("No laptop can reach the drive yet.", "quiet")]),
      ...v.codes.map(c => el("div", { className: "row" }, el("div", {}, p("Code " + groups(c.code).join("-")), p("For " + c.person + "’s test USB, works for " + until(c.until), "quiet small")), btn("drop" + c.code, "End it", () => say("drop_code", { code: c.code }), "bare")))))
    const b = v.backup
    const how = b && { wait: "Getting ready", away: "The backup drive isn’t plugged in. It catches up when it is.", copying: "Copying what’s new", done: "Up to date as of " + ago(b.when), full: "The backup drive is full. Older versions were already cleared.", trouble: "Something couldn’t be copied. It tries again by itself." }[b.state]
    out.push(el("section", {},
      el("div", { className: "row" }, el("h2", {}, "Backup"), b ? twice("nobackup", "Stop", "Stop backing up", () => say("backup_off"), "bare") : btn("backup", "Add a second drive", () => go("backup"))),
      p(b ? (b.drive ? b.drive.name + " (" + b.drive.path.slice(0, 2) + "). " : "") + how : "A second drive gets a copy of everything by itself, and keeps older versions for 30 days.", "quiet")))
    out.push(el("section", {},
      flip("awake", v.awake, "Keep this PC awake while the drive is shared", on => say("awake", { on })),
      flip("start", v.atStart, "Open BMC+ Share when you sign in to Windows", on => say("at_start", { on })),
      p("Closing this window keeps the drive shared. To stop, right-click the plus by the clock and choose Quit.", "quiet small gap")))
    return out
  },
  link() {
    if (v.code) return code()
    const input = el("input", { type: "text", value: person, maxLength: 40, "data-first": "1", spellcheck: false, "data-key": "person", oninput: e => person = e.target.value, onkeydown: e => { if (e.key === "Enter") make() } })
    const make = () => { if (!waiting) { waiting = person.trim() !== ""; say("code", { person, lasting }); draw() } }
    return [el("section", {},
      el("h2", {}, "Link a laptop"),
      el("label", { className: "field gap" }, "Whose laptop is it?", input),
      p("The other one sees this name when they’re on, and on files you both changed.", "quiet small gap"),
      flip("lasting", lasting, "It runs bmcOS from a USB that starts fresh each time. Keep the code working for 7 days.", on => { lasting = on; draw() }),
      el("div", { className: "gap" }, btn("make", waiting ? "Making a code…" : "Show the code", make, "main wide")),
      el("div", { className: "gap" }, btn("back", "Cancel", () => go("home"), "bare")))]
  },
  drive() {
    return [...chooseDrive(), btn("back", "Cancel", () => go("home"), "bare")]
  },
  backup() {
    const can = v.drives.filter(d => d.path !== v.drive?.path)
    return [el("section", {}, el("h2", {}, "Choose the backup drive"), p("It gets a folder called BMC+ Backup. Everything else on it stays as it is.", "quiet gap"),
      ...(can.length ? disks(can, d => { say("backup", { drive: d.path }); go("home") }) : [none])), btn("back", "Cancel", () => go("home"), "bare")]
  },
}
function chooseDrive() {
  const with_ = v.drives.find(d => d.backup), rest = v.drives
  const out = [el("section", {}, el("h2", {}, "Choose the drive"),
    p("It gets a folder called BMC+ Shared. The laptops can only ever reach that folder. Everything else on the drive stays private.", "quiet gap"),
    ...(rest.length ? disks(rest, d => { say("share", { drive: d.path }); go("home") }, d => d.shared ? ", has a shared folder already" : "") : [none]))]
  const empty = v.drives.filter(d => !d.shared && d !== with_)
  if (with_ && empty.length) out.push(el("section", {}, el("h2", {}, "Bring back a backup"),
    p(with_.name + " (" + with_.path.slice(0, 2) + ") holds a backup. Put it all on a new drive:", "quiet gap"),
    ...disks(empty, d => { say("share_from_backup", { drive: d.path, backup: with_.path }); go("home") })))
  return out
}
const groups = c => c.replace(/-/g, "").match(/.{1,4}/g) || []
function code() {
  return [el("section", {},
    el("h2", {}, "Code for " + v.code.person + "’s laptop"),
    el("div", { id: "code", "aria-label": "Link code" }, ...groups(v.code.code).map(g => el("span", {}, g))),
    p(v.code.lasting ? "Works for 7 days, each time the USB starts fresh. Whoever has it can link a laptop, so keep it to yourself." : "Works once, for the next " + until(v.code.until) + ".", "quiet"),
    el("ol", { className: "gap" }, el("li", {}, "On the laptop, sign in to BMC+."), el("li", {}, "Open Files and choose Shared drive."), el("li", {}, "Type the code.")),
    el("div", { className: "line gap" }, btn("back", v.code.lasting ? "Done" : "Cancel this code", () => { const c = v.code; if (!c.lasting) say("drop_code", { code: c.code }); go("home") })))]
}

function draw() {
  if (!v) return
  const at = document.activeElement?.dataset?.key, from = document.activeElement?.selectionStart, y = scrollY
  let [head, sub] = heads[v.state]
  if (v.state === "on") sub = v.people.length ? names(v.people) + (v.people.length === 1 ? " is on now." : " are on now.") : v.laptops.length ? "Nobody is on right now." : "Link a laptop to start using it."
  $("head").textContent = head; $("sub").textContent = sub
  document.body.className = v.state === "on" || v.state === "filling" || v.state === "new" ? "" : "dark"
  $("problem").hidden = !v.problem; $("problem").textContent = v.problem || ""
  $("main").replaceChildren(...pages[page]())
  if (at) { const e = document.querySelector(`[data-key="${CSS.escape(at)}"]`); e?.focus(); if (from != null && e?.setSelectionRange) e.setSelectionRange(from, from) }
  scrollTo(0, y)
}
window.show = now => {
  const linked = v && page === "link" && v.code && !now.code && now.laptops.length && JSON.stringify(now.laptops.map(l => l.id)) !== JSON.stringify(v.laptops.map(l => l.id))
  v = now
  if (v.code || v.problem) waiting = false
  if (linked) page = "home"
  const s = JSON.stringify({ ...v, now: Math.floor(v.now / 60000) })
  if (s !== last) { last = s; draw() }
}
document.addEventListener("contextmenu", e => e.preventDefault())
say("hello")
