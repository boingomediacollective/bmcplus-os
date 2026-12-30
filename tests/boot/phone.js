// The phone's side of the camera: Chrome with a pretend camera opens the laptop's page and starts. It ends when its input does.
const { chromium, devices } = require("playwright-core"), path = require("path"), fs = require("fs")
const [address, out] = process.argv.slice(2)
const say = s => { console.log("phone:", s); fs.appendFileSync(path.join(out, "phone.txt"), s + "\n") }
;(async () => {
    const b = await chromium.launch({ channel: "chrome", args: ["--use-fake-device-for-media-stream", "--use-fake-ui-for-media-stream"] })
    const g = await (await b.newContext({ ...devices["Pixel 7"], ignoreHTTPSErrors: true })).newPage()
    g.on("pageerror", e => say("page error " + e.message))
    await g.goto(address); await g.screenshot({ path: path.join(out, "phone-hello.png") })
    await g.click("#go"); await g.waitForTimeout(6000); await g.screenshot({ path: path.join(out, "phone-live.png") })
    say("sending, packed as " + await g.evaluate(() => kind))
    process.stdin.resume(); process.stdin.on("end", async () => { await g.screenshot({ path: path.join(out, "phone-later.png") }); say("page says: " + (await g.evaluate(() => document.body.innerText)).replace(/\s+/g, " ").slice(0, 200)); await b.close(); process.exit(0) })
})().catch(e => { say("failed: " + e.message); process.exit(1) })
