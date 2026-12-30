import QtQuick
import BMC.System
import "hub.js" as Words
// Every service BMC+ runs on: whether it works right now, and the way in.
HubPageBody {
    id: p
    property var app
    property var times: ({})           // service -> milliseconds, -1 when it doesn't answer
    property bool looking: false
    readonly property var list: [
        { id: "site", name: "bmcplus.tv", info: "What viewers see.", open: Hub.site, what: "Open" },
        { id: "database", name: "Database and sign-in", info: "Titles, accounts, chat and everything else BMC+ remembers.", open: "https://supabase.com/dashboard/projects", what: "Open Supabase" },
        { id: "video", name: "Videos", info: HubData.videos ? Words.many(HubData.videos.length, "video") + ", " + Words.sizeText(HubData.videos.reduce((n, v) => n + v.size, 0)) + " stored." : "Plays the videos.", open: "https://dash.cloudflare.com/?to=/:account/r2/overview", what: "Open storage" },
        { id: "live", name: "Live server", info: "Takes the stream from OBS and passes it to viewers." },
        { id: "reelbook", name: "Reel Book", info: "Scripts, shots and schedules for your productions.", open: "reel", what: "Open" },
        { id: "mail", name: "support@bmcplus.tv", info: "Mail to this address is forwarded to a founder’s own mailbox. Cloudflare decides whose.", open: "https://dash.cloudflare.com/?to=/:account/bmcplus.tv/email/routing/routes", what: "Change it" },
        { id: "sender", name: "Emails BMC+ sends", info: "Invites, sign-up and password emails go out through Resend.", open: "https://resend.com/emails", what: "See what was sent" },
        { id: "host", name: "Hosting and web address", info: "The site, the video service and bmcplus.tv itself run on Cloudflare.", open: "https://dash.cloudflare.com", what: "Open Cloudflare" },
        { id: "code", name: "Code", info: "The site and bmcOS are kept on GitHub.", open: "https://github.com/boingomediacollective", what: "Open GitHub" }]
    readonly property var down: list.filter(s => times[s.id] === -1)
    readonly property int asked: list.filter(s => times[s.id] !== undefined).length
    function look() {
        looking = true; times = ({})
        const all = ["site", "video", "live", "reelbook", "database"], keep = (id, ms) => { times = Object.assign({}, times, { [id]: ms }); if (Object.keys(times).length === all.length) looking = false }
        for (const s of all.slice(0, 4)) Hub.reach(s, ms => keep(s, ms))
        const t = Date.now(); HubData.ask("GET", "rest/v1/live_defaults?select=id", null, bad => keep("database", bad ? -1 : Date.now() - t))
    }
    Component.onCompleted: look()
    HubHead { title: "Services"; Btn { height: 38; label: p.looking ? "Checking…" : "Check again"; enabled: !p.looking; onClicked: p.look() } }
    T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: p.looking ? "Checking that everything answers…" : p.down.length ? p.down.map(s => s.name).join(" and ") + (p.down.length > 1 ? " don’t answer." : " doesn’t answer.") + " If your own Wi-Fi works, the trouble is at the service itself." : "Everything answers." }
    Column {
        width: parent.width
        Repeater {
            model: p.list
            Item {
                id: s
                required property var modelData
                required property int index
                readonly property var ms: p.times[modelData.id]
                readonly property bool checked: ["site", "database", "video", "live", "reelbook"].includes(modelData.id)
                width: parent.width; height: Math.max(66, tx.implicitHeight + 24)
                Rectangle { visible: s.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
                Column { id: tx; spacing: 3; width: parent.width - 330; anchors.verticalCenter: parent.verticalCenter
                    T { text: s.modelData.name; width: parent.width; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.Medium }
                    T { text: s.modelData.info; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap } }
                HubDot { visible: s.checked; width: 130; anchors { right: parent.right; rightMargin: 170; verticalCenter: parent.verticalCenter } tone: s.ms === undefined ? "off" : s.ms < 0 ? "live" : s.ms > 3000 ? "wait" : "good"; text: s.ms === undefined ? "Checking…" : s.ms < 0 ? "No answer" : s.ms > 3000 ? "Slow" : "Working" }
                Btn { visible: !!s.modelData.open; label: s.modelData.what ?? ""; anchors { right: parent.right; verticalCenter: parent.verticalCenter } onClicked: s.modelData.open === "reel" ? p.app.reel() : p.app.browse(s.modelData.open) }
            }
        }
    }
}
