import QtQuick
import BMC.System
// Settings, Firewall and defender. The first lines answer the only everyday question: is everything all right?
Column {
    id: sec
    readonly property var now: Guard.now
    readonly property var list: now.list ?? ({})
    readonly property var aside: now.aside ?? []
    readonly property var found: now.found ?? []
    readonly property var ports: now.ports ?? []
    readonly property var paused: now.paused ?? null
    readonly property var net: Guard.network
    readonly property bool there: Guard.answering
    // What matters most goes first; everything else is fine when none of these apply.
    readonly property string mood: !there ? "gone" : paused ? "paused" : found.length ? "found" : !now.defender ? "off" : !now.firewall ? "open" : !now.firewall_ok ? "broken" : "fine"
    readonly property bool bad: !["fine", "off", "open"].includes(mood)
    property string say
    width: parent ? parent.width : 0
    Component.onCompleted: Guard.looking = true
    Component.onDestruction: Guard.looking = false

    function ago(t) {
        const m = Math.round((Date.now() / 1000 - t) / 60)
        return m < 2 ? "just now" : m < 60 ? m + " minutes ago" : m < 120 ? "an hour ago" : m < 1440 ? Math.round(m / 60) + " hours ago" : m < 2880 ? "yesterday" : Math.round(m / 1440) + " days ago"
    }
    function count(n, one, many) { return n === 1 ? "1 " + one : Number(n).toLocaleString(Qt.locale("en_US"), "f", 0) + " " + many }
    function send(q, then) {
        say = ""
        Guard.ask(q, a => {
            if (a.need) { pin.start(q, then); return }
            if (a.problem) { say = a.problem; return }
            if (then) then(a)
        })
    }

    // ---- How things are
    Item {
        width: parent.width; height: Math.max(56, words.implicitHeight)
        Glyph { id: sh; name: sec.mood === "fine" ? "shield" : "shield-ask"; size: 52; x: -4; color: sec.bad ? Theme.error : sec.mood === "fine" ? Theme.good : Theme.quiet }
        Column {
            id: words
            anchors { left: sh.right; leftMargin: 14; right: act.left; rightMargin: 14; verticalCenter: parent.verticalCenter } spacing: 3
            T { width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 18; font.weight: Font.DemiBold
                text: ({ gone: "The defender isn’t answering", paused: "A program was paused", found: sec.count(sec.found.length, "file needs", "files need") + " your decision", off: "The defender is off", open: "The firewall is off", broken: "The firewall didn’t start", fine: "This laptop is protected" })[sec.mood] }
            T { width: parent.width; wrapMode: Text.WordWrap; quiet: true; font.pixelSize: 13
                text: sec.now.scan ? sec.count(sec.now.scan.done, "file", "files") + " checked so far"
                    : ({ gone: "It starts again by itself. If this stays, restart the laptop.", off: "New files and programs aren’t checked.", open: "Other devices on your network can reach this laptop.", broken: "Nothing can get in, but home sharing and open ports don’t work. Restart the laptop." })[sec.mood]
                    ?? (sec.now.last_scan ? "Everything was last checked " + sec.ago(sec.now.last_scan) + "." : "New files and programs are checked as they arrive.") }
        }
        Btn { id: act; visible: sec.there && sec.now.defender; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            label: sec.now.scan ? "Stop" : "Check everything"; onClicked: sec.send({ do: "scan", value: !sec.now.scan }) }
    }
    T { visible: sec.say; text: sec.say; color: Theme.error; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap; topPadding: 10 }
    Item { width: 1; height: 14 }

    // ---- Waiting for a decision
    Line {
        visible: !!sec.paused; title: (sec.paused?.name ?? "") + " is paused"
        info: "It scrambled " + sec.count(sec.paused?.count ?? 0, "file", "files") + " in " + (sec.paused?.folder ?? "") + " within a minute, the way ransomware does."
        Row { spacing: 8; Btn { label: "Let it go on"; onClicked: sec.send({ do: "resume" }) } Btn { label: "Stop it"; main: true; onClicked: sec.send({ do: "end-paused" }) } }
    }
    Repeater {
        model: sec.found
        Line {
            required property var modelData
            title: modelData.name
            info: (modelData.word === "known" ? "On the list of known harmful files." : modelData.word === "looks" ? "Looks a lot like harmful programs. It’s part of an installed Windows program, so it wasn’t moved." : "The defender isn’t sure about it, so it won’t open.")
            Row { spacing: 8; Btn { label: "Allow"; Accessible.name: "Allow " + modelData.name; onClicked: sec.send({ do: "allow", sha: modelData.sha }) } Btn { label: "Set aside"; Accessible.name: "Set aside " + modelData.name; main: true; onClicked: sec.send({ do: "set-aside", sha: modelData.sha }) } }
        }
    }

    // ---- Defender
    component Head: T { font.pixelSize: 17; font.weight: Font.DemiBold; topPadding: 26; bottomPadding: 6 }
    Column {
        visible: sec.there; width: parent.width
        Head { text: "Defender" }
        Line { first: true; title: "Check files and programs"; info: "When they’re saved, and again before they run. Harmful ones are set aside."
            Switch { label: parent.parent.title; on: sec.now.defender ?? false; onFlipped: v => sec.send({ do: "defender", value: v }) } }
        Line { title: "Learned protection"; info: sec.now.model ? "Recognizes harmful Windows programs nobody has listed yet. It works on this laptop, and your files never leave it." : "It isn’t in this version of bmcOS."
            T { text: sec.now.model && sec.now.defender ? "On" : "Off"; quiet: true } }
        Line { title: "Known harmful files"
            info: ({ usb: "Not used while bmcOS runs from the USB, because it needs room on a drive.", getting: "Downloading the list…", waiting: "The list isn’t here yet. It downloads by itself when you’re online.",
                ready: sec.count(sec.list.count ?? 0, "file", "files") + " on the list, updated " + sec.ago(sec.list.time ?? 0) + "." })[sec.list.state] ?? ""
            T { text: sec.list.state === "ready" ? (sec.list.getting ? "Updating" : "Ready") : sec.list.state === "getting" ? "Downloading" : "Not yet"; quiet: true } }
        Line { title: "Files being scrambled"; info: "Pauses a program that quickly encrypts many of your files, and asks you."
            T { text: sec.now.defender ? "On" : "Off"; quiet: true } }

        Head { visible: sec.aside.length; text: "Set aside" }
        Repeater {
            model: sec.aside
            Line {
                required property var modelData; required property int index
                first: index === 0; title: modelData.name
                info: (modelData.word === "known" ? "Known harmful file" : "Looks harmful") + (modelData.what === "Test" ? " (test file)" : modelData.what && modelData.what !== "Malware" ? " (" + modelData.what.toLowerCase() + ")" : "") + ", " + sec.ago(modelData.time)
                Row { spacing: 8; Btn { label: "Put back"; Accessible.name: "Put back " + modelData.name; onClicked: sec.send({ do: "put-back", id: modelData.id }, a => Shell.notify("check", modelData.name, "It’s back where it was.")) }
                    Btn { label: "Delete"; Accessible.name: "Delete " + modelData.name; onClicked: sec.send({ do: "delete", id: modelData.id }) } }
            }
        }

        // ---- Firewall
        Head { text: "Firewall" }
        Line { first: true; title: "Block visitors"; info: "Nothing on the network gets in unless this laptop asked for it." + (Guard.blocked > 0 ? " Turned away " + sec.count(Guard.blocked, "visit", "visits") + " since it started." : "")
            Switch { label: parent.parent.title; on: sec.now.firewall ?? false; onFlipped: v => sec.send({ do: "firewall", value: v }) } }
        Line { visible: !!sec.net.id; title: "This is my home network"
            info: sec.net.open ? (sec.net.name ?? "") + " has no password, so it can’t be a home network." : (sec.net.name ?? "") + ". At home, other devices can find this laptop and send it files."
            Switch { visible: !sec.net.open; label: parent.parent.title; on: Guard.home; onFlipped: v => sec.send({ do: "home", id: sec.net.id, value: v }) } }
        Line { title: "Block everything"; info: "Also closes home sharing and the ports below. Good for hotels and events."
            Switch { label: parent.parent.title; on: sec.now.strict ?? false; onFlipped: v => sec.send({ do: "strict", value: v }) } }
        Repeater {
            model: sec.ports
            Line { required property var modelData; title: modelData.name || "Port " + modelData.port; info: "Port " + modelData.port + (modelData.udp ? ", UDP" : ", TCP") + (sec.now.strict ? ". Closed while everything is blocked." : ". Open on every network.")
                Btn { label: "Close"; Accessible.name: "Close port " + modelData.port; onClicked: sec.send({ do: "port-remove", port: modelData.port, udp: modelData.udp }) } }
        }
        Line {
            title: "Open a port"; info: "For a game or program that tells you to."
            Row {
                spacing: 8
                Field { id: pn; label: "What it’s for"; hint: "Name"; width: 116; height: 34; input.font.pixelSize: 14 }
                Field { id: pp; label: "Port number"; hint: "Port"; numbers: true; width: 84; height: 34; input.font.pixelSize: 14; input.maximumLength: 5 }
                Chips { id: pu; anchors.verticalCenter: parent.verticalCenter; options: [{ id: "tcp", name: "TCP" }, { id: "udp", name: "UDP" }]; value: "tcp"; onPicked: id => value = id }
                Btn { anchors.verticalCenter: parent.verticalCenter; label: "Open"; enabled: pp.text; onClicked: sec.send({ do: "port-add", port: parseInt(pp.text) || 0, udp: pu.value === "udp", name: pn.text.trim() }, () => { pn.text = ""; pp.text = "" }) }
            }
        }

    }
    // ---- Apps without internet. Windows programs that share a space share the choice.
    Column {
        width: parent.width; visible: net.count
        Head { text: "Apps that may use the internet" }
        Repeater {
            id: net
            model: Programs.installed.filter(a => a.main && a.id !== "brave")
            Line {
                required property var modelData; required property int index
                readonly property string key: modelData.windows || modelData.id
                first: index === 0; title: modelData.name; info: Guard.offline.includes(key) ? "No internet, from the next time it opens" : ""
                Switch { label: modelData.name + " may use the internet"; on: !Guard.offline.includes(key); onFlipped: v => Guard.setOffline(key, !v) }
            }
        }
    }
    T { topPadding: 18; quiet: true; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 13
        text: "No defender catches everything. Only open programs from people and sites you trust, and keep a copy of important work. Videos, music and pictures aren’t checked, so exports stay fast." }

    // ---- The PIN, for anything that lowers protection
    Rectangle {
        id: pin
        property var question
        property var then
        property string why
        property bool busy: false
        function start(q, t) { question = q; then = t; why = ""; secret.text = ""; visible = true; secret.input.forceActiveFocus() }
        function go() {
            if (busy || !secret.text) return
            busy = true
            const q = Object.assign({}, question, { secret: secret.text, pin: Account.usesPin && secret.text.length === Account.pinLength && /^\d+$/.test(secret.text) })
            Guard.ask(q, a => { busy = false; secret.text = ""; if (a.problem || a.need) { why = a.problem ?? "Type it once more."; return } visible = false; if (then) then(a) })
        }
        parent: sec.Window.contentItem; anchors.fill: parent; visible: false; color: Qt.rgba(0, 0, 0, .5); z: 90
        Keys.onEscapePressed: visible = false
        MouseArea { anchors.fill: parent; hoverEnabled: true }
        Glass {
            tint: Theme.solid; radius: 16; width: Math.min(380, parent.width - 40); height: pc.implicitHeight + 44; anchors.centerIn: parent
            Column {
                id: pc
                x: 22; y: 22; width: parent.width - 44; spacing: 8
                T { text: Account.usesPin ? "Type your PIN" : "Type your password"; font.pixelSize: 18; font.weight: Font.DemiBold }
                T { text: "This lowers your protection, so bmcOS checks that it’s you."; quiet: true; width: parent.width; wrapMode: Text.WordWrap; bottomPadding: 6 }
                Field { id: secret; label: Account.usesPin ? "PIN or password" : "Password"; secret: true; width: parent.width; height: 42; onAccepted: pin.go() }
                T { visible: pin.why; text: pin.why; color: Theme.error; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap }
                Item { width: 1; height: 4 }
                Row { spacing: 8; anchors.right: parent.right; Btn { label: "Cancel"; onClicked: pin.visible = false } Btn { label: "Continue"; main: true; enabled: !pin.busy && secret.text; onClicked: pin.go() } }
            }
        }
    }
}
