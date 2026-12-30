import QtQuick
import QtQuick.Controls.Basic
import BMC.System
import "hub.js" as Words
// Going live with OBS, what is planned, and the chat while on air.
HubPageBody {
    id: l
    readonly property var on: HubData.onAir[0] ?? null
    readonly property var past: HubData.streams.filter(s => s.ended)
    property var people: []
    property var chat: []
    property bool older: false
    property var words: null           // words the chat refuses; null until read
    property bool crowd: false
    Component.onCompleted: readWords()
    function readWords() { HubData.ask("GET", "rest/v1/chat_blocked_words?select=word&order=word", null, (bad, v) => { if (!bad) words = v.map(w => w.word) }) }
    function block(text) {
        const w = text.trim().toLowerCase()
        if (!/^[a-z0-9 ]{2,40}$/.test(w)) { HubData.said("Use 2 to 40 letters or numbers.", true, null); return false }
        HubData.change("POST", "rest/v1/chat_blocked_words", { word: w }, bad => { HubData.said(bad || "“" + w + "” is blocked in chat.", !!bad, null); readWords() }); return true
    }
    function mute(m, minutes, words_) { act("POST", "rest/v1/chat_timeouts?on_conflict=user_id", { user_id: m.user_id, until: new Date(Date.now() + minutes * 60000).toISOString() }, m.name + " can’t chat for " + words_ + ".", "return=representation,resolution=merge-duplicates") }
    function look() {
        HubData.loadStreams()
        if (!on) { people = []; chat = []; return }
        HubData.ask("POST", "rest/v1/rpc/watching_now", { stream: on.id }, (bad, v) => { if (!bad) people = v })
        HubData.ask("GET", "rest/v1/live_chat?select=id,user_id,name,body,created_at,role&hidden=is.false&order=created_at.desc&limit=60&stream_id=eq." + on.id, null, (bad, v) => { if (!bad && JSON.stringify(v) !== JSON.stringify(chat)) chat = v })
    }
    onOnChanged: Qt.callLater(look)
    Timer { interval: 6000; repeat: true; running: l.visible && Session.signedIn && l.Window.active; triggeredOnStart: true; onTriggered: l.look() }
    function act(method, path, body, words, prefer) { HubData.change(method, path, body, bad => { HubData.said(bad || words, !!bad, null); look() }, prefer) }

    HubHead { title: "Live"; Btn { height: 38; label: "Plan a live"; icon: "plus"; onClicked: l.app.edit("stream") } }

    Rectangle {
        width: parent.width; height: now.implicitHeight + 40; radius: 12; color: Theme.fill
        Column {
            id: now
            x: 20; y: 20; width: parent.width - 40; spacing: 14
            Item {
                width: parent.width; height: 44
                Column {
                    spacing: 3; width: parent.width - 160; anchors.verticalCenter: parent.verticalCenter
                    HubDot { width: parent.width; size: 18; tone: l.on ? "live" : "off"; text: l.on ? l.on.name + " is on air" : "Off air" }
                    T { quiet: true; width: parent.width; elide: Text.ElideRight; leftPadding: 17; text: l.on ? "Started " + Words.ago(l.on.starts_at, HubData.now) + ". " + (l.people.length ? Words.many(l.people.length, "person is", "people are") + " watching." : "Nobody is watching yet.") : "The site goes live by itself a few seconds after you start streaming in OBS." }
                }
                Btn { visible: !!l.on; label: "End the live"; main: true; height: 38; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    onClicked: l.app.confirm("End " + l.on.name + "?", "It ends for everyone watching. Stop streaming in OBS too, or the site goes live again.", "End it", () => HubData.quick("streams", l.on.id, { is_live: false, ended: true }, "The live has ended.")) }
            }
            Row {
                visible: !l.on; spacing: 8
                HubWell { id: key; width: 280; hint: HubData.streamKey ? "Stream key is set" : "Stream key"; secret: true; most: 300; text: ""; onAccepted: obs.clicked() }
                Btn {
                    id: obs
                    readonly property bool has: Programs.has("obs")
                    height: 38; main: true; label: "Open OBS"; enabled: has && (key.text.trim() !== "" || HubData.streamKey !== "")
                    onClicked: {
                        if (!enabled) return
                        if (key.text.trim()) HubData.streamKey = key.text.trim()
                        const bad = Hub.setUpObs(HubData.streamKey)
                        if (bad) { HubData.said(bad, true, null); return }
                        key.text = ""
                        Programs.open["obs"] > 0 ? Programs.show("obs") : Programs.start("obs", ["--profile", "BMC+"])
                    }
                }
            }
            T { visible: !l.on; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap; text: obs.has ? "Your stream key is the one set on the BMC live server. BMC Hub puts it into OBS under the profile “BMC+”, with the right video settings for this laptop. Then press Start Streaming in OBS." : "OBS isn’t in this version of bmcOS." }
        }
    }

    // ---- While on air ----
    Rectangle {
        visible: !!l.on; width: parent.width; height: cc.implicitHeight + 36; radius: 12; color: Theme.fill
        Column {
            id: cc
            x: 20; y: 18; width: parent.width - 40; spacing: 12
            Item { width: parent.width; height: 32
                T { text: "Chat"; font.pixelSize: 16; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                Row { spacing: 10; anchors.right: parent.right
                    T { text: "Slow mode"; quiet: true; height: 30; verticalAlignment: Text.AlignVCenter }
                    Chips { value: String(l.on?.slow_mode ?? 0); options: [{ id: "0", name: "Off" }, { id: "5", name: "5 sec" }, { id: "10", name: "10 sec" }, { id: "30", name: "30 sec" }]; onPicked: v => l.act("PATCH", "rest/v1/streams?id=eq." + l.on.id, { slow_mode: Number(v) }, v === "0" ? "Slow mode is off." : "Slow mode is on.") } } }
            Btn { visible: l.people.length > 0; label: l.crowd ? "Hide who’s watching" : "Who’s watching (" + l.people.length + ")"; icon: "person"; onClicked: l.crowd = !l.crowd }
            Flow { visible: l.crowd && l.people.length > 0; width: parent.width; spacing: 6
                Repeater { model: l.crowd ? l.people : []; Rectangle { required property var modelData; width: Math.min(cc.width, pn.implicitWidth + 22); height: 28; radius: 7; color: Theme.fill2; T { id: pn; text: parent.modelData.name || parent.modelData.email || "A viewer"; width: parent.width - 22; elide: Text.ElideRight; anchors.centerIn: parent } } } }
            Row {
                width: parent.width; spacing: 8
                HubWell { id: pin; width: parent.width - pinIt.width - 8; hint: l.on?.pinned ? "Pinned: " + l.on.pinned : "Pin a message for everyone"; most: 300; onAccepted: pinIt.clicked() }
                Btn { id: pinIt; height: 38; label: l.on?.pinned && !pin.text.trim() ? "Unpin" : "Pin"; enabled: pin.text.trim() !== "" || !!l.on?.pinned
                    onClicked: { if (!enabled) return; const t = pin.text.trim(); l.act("PATCH", "rest/v1/streams?id=eq." + l.on.id, { pinned: t || null }, t ? "Pinned." : "Unpinned."); pin.text = "" } }
            }
            T { visible: !l.chat.length; quiet: true; text: "No messages yet." }
            ListView {
                id: talk
                visible: l.chat.length > 0; width: parent.width; height: Math.min(320, contentHeight); clip: true; model: l.chat; ScrollBar.vertical: ScrollBar {}
                delegate: Item {
                    id: m
                    required property var modelData
                    width: ListView.view.width; height: Math.max(40, words.implicitHeight + 16)
                    HoverHandler { id: over }
                    Column { id: words; spacing: 1; width: parent.width - 170; anchors.verticalCenter: parent.verticalCenter
                        T { text: m.modelData.name + (m.modelData.role === "staff" ? ", staff" : ""); quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight }
                        T { text: m.modelData.body; width: parent.width; wrapMode: Text.Wrap } }
                    Row { spacing: 6; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        opacity: over.hovered || a.activeFocus || b.activeFocus ? 1 : .35
                        Btn { id: a; label: "Hide"; onClicked: l.act("PATCH", "rest/v1/live_chat?id=eq." + m.modelData.id, { hidden: true }, "The message is hidden.") }
                        Btn { id: b; label: "More"; onClicked: { rest.about = m.modelData; rest.parent = b; rest.open() } } }
                }
            }
        }
    }

    Popup {
        id: rest
        property var about: ({})
        x: (parent?.width ?? 0) - width; y: 34; width: 230; padding: 6
        background: Rectangle { radius: 10; color: Theme.light ? "#ffffff" : "#1a2030"; border.color: Theme.ring }
        component Pick: Press { id: k; property string text; label: text; solid: true; width: parent.width; height: 34; radius: 6; Rectangle { anchors.fill: parent; radius: 6; color: k.hovered ? Theme.fill2 : "transparent" } T { text: k.text; x: 10; width: parent.width - 20; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter } }
        contentItem: Column {
            readonly property bool staff: rest.about.role === "staff"
            Pick { text: "Pin this message"; onClicked: { rest.close(); l.act("PATCH", "rest/v1/streams?id=eq." + l.on.id, { pinned: rest.about.body.slice(0, 300) }, "Pinned.") } }
            Pick { visible: !parent.staff; text: "Mute for 10 minutes"; onClicked: { rest.close(); l.mute(rest.about, 10, "10 minutes") } }
            Pick { visible: !parent.staff; text: "Mute for an hour"; onClicked: { rest.close(); l.mute(rest.about, 60, "an hour") } }
            Pick { visible: !parent.staff; text: "Mute for a day"; onClicked: { rest.close(); l.mute(rest.about, 1440, "a day") } }
            Pick { visible: !parent.staff; text: "Hide everything they wrote"; onClicked: { rest.close(); l.act("PATCH", "rest/v1/live_chat?stream_id=eq." + l.on.id + "&user_id=eq." + rest.about.user_id, { hidden: true }, "Everything " + rest.about.name + " wrote is hidden.") } }
        }
    }

    // ---- Planned ----
    T { text: "Coming up"; font.pixelSize: 16; font.weight: Font.DemiBold }
    T { visible: !plans.count; quiet: true; text: "No lives or premieres are planned." }
    Column {
        width: parent.width
        Repeater {
            id: plans
            model: HubData.coming.filter(c => !(c.kind === "Live" && c.on))
            Item {
                id: c
                required property var modelData
                required property int index
                readonly property bool live: modelData.kind === "Live"
                width: parent.width; height: 64
                Rectangle { visible: c.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
                HubStill { id: still; width: 78; height: 44; glyph: c.live ? "live" : "film"; source: HubData.picture(c.live ? c.modelData.row.background_url : HubData.episodes.find(e => e.id === c.modelData.id)?.thumbnail_url); anchors.verticalCenter: parent.verticalCenter }
                Column { spacing: 3; anchors { left: still.right; leftMargin: 14; right: tools.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    T { text: c.modelData.name; width: parent.width; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.Medium }
                    HubDot { width: parent.width; size: 13; tone: c.modelData.on ? "live" : c.modelData.draft ? "off" : "wait"; text: c.modelData.kind + ", " + (c.modelData.on ? "on now" : c.modelData.at ? Words.low(Words.when(c.modelData.at, HubData.now, Shell.clock24)) : "no time yet") + (c.modelData.draft ? ", hidden" : "") } }
                Row {
                    id: tools
                    spacing: 6; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    Btn { visible: c.live; label: "Edit"; onClicked: l.app.edit("stream", c.modelData.row) }
                    Btn { visible: c.live && !l.on; label: "Put on air"; onClicked: l.app.confirm("Put " + c.modelData.name + " on air now?", "Use this when you already stream in OBS and the site didn’t go live by itself. Viewers see it right away.", "Put on air", () => HubData.quick("streams", c.modelData.id, { is_live: true, published: true, starts_at: new Date().toISOString() }, c.modelData.name + " is on air.")) }
                    Btn { visible: !c.live; label: c.modelData.on ? "End premiere" : "Cancel premiere"; onClicked: l.app.confirm((c.modelData.on ? "End" : "Cancel") + " this premiere?", "The video stays on the site, ready to watch any time.", c.modelData.on ? "End it" : "Cancel premiere", () => HubData.change("PATCH", "rest/v1/premieres?title_id=eq." + c.modelData.id, { ended_at: new Date().toISOString(), updated_at: new Date().toISOString() }, bad => { HubData.said(bad || "The premiere is off.", !!bad, null); HubData.load() })) }
                }
            }
        }
    }

    // ---- The next live's own words ----
    Rectangle {
        width: parent.width; height: nx.implicitHeight + 36; radius: 12; color: Theme.fill
        Column {
            id: nx
            x: 20; y: 18; width: Math.min(560, parent.width - 40); spacing: 14
            T { text: "When you go live without a plan"; font.pixelSize: 16; font.weight: Font.DemiBold }
            HubWell { id: nn; label: "Title"; most: 80; text: HubData.next.name }
            HubWell { id: nd; label: "Description"; lines: 2; most: 500; text: HubData.next.description }
            HubPicture { id: np; label: "Cover picture"; url: HubData.picture(HubData.next.background_url); chooser: l.app?.chooser; info: "Wide pictures, 16:9, look best." }
            Btn {
                label: busy ? "Saving…" : "Save"; property bool busy: false
                enabled: !busy && nn.text.trim() !== "" && (np.touched || nn.text !== HubData.next.name || nd.text !== HubData.next.description)
                onClicked: {
                    busy = true
                    const save = url => HubData.change("POST", "rest/v1/live_defaults?on_conflict=id", { id: 1, name: nn.text.trim(), description: nd.text.trim(), background_url: url }, (bad, rows) => { busy = false; HubData.said(bad || "Saved.", !!bad, null); if (!bad) { HubData.next = rows[0]; np.file = ""; np.gone = false } }, "return=representation,resolution=merge-duplicates")
                    if (np.file) Hub.storePicture("art", "", np.file, 1920, 1920, false, (bad, path) => { if (bad) { busy = false; HubData.said(bad, true, null) } else save(HubData.art(path)) })
                    else save(np.gone ? null : HubData.next.background_url)
                }
            }
        }
    }
    Rectangle {
        visible: l.words !== null; width: parent.width; height: bw.implicitHeight + 36; radius: 12; color: Theme.fill
        Column {
            id: bw
            x: 20; y: 18; width: parent.width - 40; spacing: 12
            T { text: "Blocked words"; font.pixelSize: 16; font.weight: Font.DemiBold }
            T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "Chat refuses any message with one of these in it." }
            Row { spacing: 8; HubWell { id: nw; width: 240; hint: "Add a word"; most: 40; onAccepted: if (l.block(text)) text = "" } Btn { height: 38; label: "Block"; enabled: nw.text.trim() !== ""; onClicked: if (l.block(nw.text)) nw.text = "" } }
            Flow { visible: (l.words ?? []).length > 0; width: parent.width; spacing: 6
                Repeater { model: l.words ?? []; Btn { required property string modelData; label: modelData; icon: "close"; Accessible.name: "Allow " + modelData; onClicked: HubData.change("DELETE", "rest/v1/chat_blocked_words?word=eq." + encodeURIComponent(modelData), null, bad => { HubData.said(bad || "“" + modelData + "” is allowed again.", !!bad, null); l.readWords() }) } } }
        }
    }
    Btn { visible: l.past.length > 0; label: l.older ? "Hide past lives" : "Past lives (" + l.past.length + ")"; onClicked: l.older = !l.older }
    Column {
        visible: l.older; width: parent.width
        Repeater { model: l.older ? l.past : []; Item { required property var modelData; width: parent.width; height: 40
            T { text: modelData.name; width: parent.width - 220; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
            T { text: modelData.starts_at ? Words.when(modelData.starts_at, HubData.now, Shell.clock24) : ""; quiet: true; anchors { right: del.left; rightMargin: 12; verticalCenter: parent.verticalCenter } }
            Btn { id: del; label: ""; icon: "trash"; Accessible.name: "Delete " + modelData.name; anchors { right: parent.right; verticalCenter: parent.verticalCenter } onClicked: HubData.remove("streams", modelData, modelData.name) } } }
    }
}
