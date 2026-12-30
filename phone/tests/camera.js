// A pretend phone: Chromium with a pretend camera opens the page the laptop shows.   node camera.js BMC_PHONE OUT_DIR
// The pictures "Phone camera" would show are kept in a plain file (BMC_PHONE_CAMERA). Needs Playwright and ffmpeg.
const { chromium, devices } = require("playwright"), { spawn, execFileSync } = require("child_process"), fs = require("fs"), path = require("path")
const [bin, out] = process.argv.slice(2), SIZE = 1280 * 720 * 1.5
let bad = 0
const check = (what, ok, more = "") => { console.log(ok ? "ok  " : "BAD ", what, ok ? "" : more); if (!ok) bad++ }
const wait = ms => new Promise(r => setTimeout(r, ms))
;(async () => {
    fs.mkdirSync(out, { recursive: true })
    const frame = path.join(out, "frame"); fs.rmSync(frame, { force: true })
    const p = spawn(bin, [path.join(out, "keep")], { env: { ...process.env, BMC_PHONE_CAMERA: frame, BMC_PHONE_CAMERA_PORT: "53528", BMC_PHONE_PORT: "53527" }, stdio: ["pipe", "pipe", "inherit"] })
    let cam = {}, rest = ""
    p.stdout.on("data", d => { rest += d; const l = rest.split("\n"); rest = l.pop(); for (const x of l) { const v = JSON.parse(x); if (v.camera) cam = v.camera } })
    const say = v => p.stdin.write(JSON.stringify(v) + "\n")
    const until = async (f, ms = 8000) => { const t = Date.now(); while (Date.now() - t < ms) { if (f()) return true; await wait(100) } return false }
    const shot = name => execFileSync("ffmpeg", ["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "yuv420p", "-s", "1280x720", "-i", frame, path.join(out, name)])
    const mean = () => { const b = fs.readFileSync(frame); let s = 0; for (let i = 0; i < 921600; i += 97) s += b[i]; return s / (921600 / 97) }
    say({ do: "camera", on: true })
    check("turns on, with an address and a square code", await until(() => cam.on && /^https:\/\/[\d.]+:53528\/c\/[0-9a-f]{32}$/.test(cam.address) && cam.square.length > 20), JSON.stringify(cam))
    await wait(1200); shot("waiting.png")
    check("shows the waiting picture", fs.statSync(frame).size === SIZE && mean() > 17)
    const browser = await chromium.launch({ args: ["--use-fake-device-for-media-stream", "--use-fake-ui-for-media-stream"] })
    async function phone(kind, turned) {
        const d = devices[turned ? "Pixel 7 landscape" : "Pixel 7"]
        const c = await browser.newContext({ ...d, ignoreHTTPSErrors: true }), g = await c.newPage()
        g.on("pageerror", e => check("no errors on the page", false, e.message)); g.on("console", m => { if (m.type() === "error") console.log("     page:", m.text()) })
        if (kind === "jpeg") await g.addInitScript(() => delete window.VideoEncoder)
        await g.goto(cam.address.replace(/\/\/[\d.]+/, "//127.0.0.1"))
        return g
    }
    const g = await phone("any")
    await g.waitForTimeout(400); await g.screenshot({ path: path.join(out, "phone-hello.png") })
    await g.click("#go")
    check("a phone is the camera", await until(() => cam.phone === "Android"), JSON.stringify(cam))
    check("at 15 pictures a second or more", await until(() => cam.fps >= 15, 12000), cam.fps)
    console.log("     packed as", await g.evaluate(() => kind), "at", cam.fps, "a second")
    const pid = execFileSync("pgrep", ["-n", "-x", "bmc-phone"]).toString().trim()
    const used = () => { const t = fs.readFileSync(`/proc/${pid}/stat`, "utf8").split(" "); return (+t[13] + +t[14]) / 100 }
    const u = used(); await wait(4000); console.log("     processor, without ffmpeg:", ((used() - u) / 4 * 100).toFixed(0) + "%")
    await g.screenshot({ path: path.join(out, "phone-live.png") }); shot("live.png")
    const a = fs.readFileSync(frame); await wait(500); check("the picture moves", !a.equals(fs.readFileSync(frame)))
    // How long a picture takes: the page turns white, and we look when the camera does.
    await g.evaluate(() => { const old = picture; window.t0 = 0; picture = () => { old(); if (window.white) { pen.fillStyle = "#fff"; pen.fillRect(0, 0, W, H); window.t0 ||= Date.now() } return true } })
    await g.evaluate(() => window.white = true)
    let t1 = 0; await until(() => mean() > 220 && (t1 = Date.now()), 4000)
    const late = t1 - await g.evaluate(() => window.t0); check("within a quarter of a second", t1 && late < 250, late); console.log("     late by about", late, "ms")
    await g.evaluate(() => window.white = false)
    const other = await phone("any"); await other.evaluate(() => { }); const code = await other.evaluate(async () => (await fetch(base + "/v?s=1234567890&n=0&k=evil", { method: "POST" })).status)
    check("nonsense is refused", code === 400)
    const wrong = await other.evaluate(async () => (await fetch("/c/" + "0".repeat(32))).status); check("a wrong key gets nothing", wrong === 404)
    const junk = await other.evaluate(async () => { const b = new Uint8Array(9e4); crypto.getRandomValues(b.subarray(0, 6e4)); new DataView(b.buffer).setUint32(0, 9e4 - 4); return (await fetch(base + "/v?s=junkjunkjunk&n=0&k=h264", { method: "POST", body: b })).status })
    check("junk doesn't stop it", junk === 200 && await until(() => mean() < 220 && cam.fps >= 10, 12000), junk + " " + cam.fps)
    await g.click("#end"); check("stops when the phone does", await until(() => cam.phone === "")); await g.screenshot({ path: path.join(out, "phone-ended.png") })
    const j = await phone("jpeg", true); await j.click("#go")
    check("also a phone that can only send photos", await until(() => cam.phone && cam.fps >= 5, 12000), JSON.stringify(cam.fps)); console.log("     at", cam.fps, "a second"); await j.waitForTimeout(500); await j.screenshot({ path: path.join(out, "phone-sideways.png") }); shot("live-jpeg.png")
    const old = cam.address; say({ do: "camera", on: false }); check("turns off", await until(() => !cam.on)); check("and says so on the phone", await j.waitForFunction(() => /ended|Looking/.test(document.body.innerText), null, { timeout: 9000 }).then(() => true, () => false))
    say({ do: "camera", on: true }); await until(() => cam.on); check("a new key every time", cam.address !== old)
    await browser.close(); p.stdin.end(); await wait(900); check("ends with the desktop", p.exitCode === 0, p.exitCode)
    process.exit(bad ? 1 : 0)
})().catch(e => { console.error(e); process.exit(1) })
