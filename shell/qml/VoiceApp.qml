import QtQuick
import QtMultimedia
import BMC.System
// Voice Recorder: record a microphone, play it back, name it.
FocusScope {
    id: a
    property string playing
    property string naming
    property string problem
    property string mic: Desk.load("voiceMic", "")
    onMicChanged: Desk.save("voiceMic", mic)
    readonly property bool busy: v.state === "on" || v.state === "held"
    readonly property string title: "Voice Recorder"
    focus: true
    Voice {
        id: v
        onSaved: path => { a.problem = ""; b.refresh(); a.playing = "" }
        onFailed: why => a.problem = why
    }
    Browser { id: b; Component.onCompleted: go(v.folder); function refresh() { go(v.folder) } }
    readonly property var takes: b.items.filter(i => i.kind === "sound").slice().sort((x, y) => x.name < y.name ? 1 : -1)
    function time(s) { const m = Math.floor(s / 60), h = Math.floor(m / 60); return (h ? h + ":" + ("0" + m % 60).slice(-2) : m) + ":" + ("0" + Math.floor(s) % 60).slice(-2) }
    function listen(p) { if (playing === p) { mp.playbackState === MediaPlayer.PlayingState ? mp.pause() : mp.play(); return } playing = p; mp.source = Desk.fileUrl(p); mp.play() }
    function keepOpen() { if (!busy) return false; leave.shown = true; return true }
    signal done()
    MediaPlayer { id: mp; audioOutput: AudioOutput {} }
    Shortcut { sequence: "Ctrl+R"; onActivated: a.busy ? v.stop() : v.start(a.mic) }
    Pop { id: menu }
    Binding { target: Shell; property: "watching"; value: true; when: a.busy }     // nothing locks in the middle of a recording

    Item {
        id: top
        width: parent.width; height: 250
        T { text: a.busy ? a.time(v.seconds) : v.state === "finishing" ? "Saving…" : "Ready"; y: 26; font.pixelSize: 46; font.weight: Font.DemiBold; font.letterSpacing: -1; font.features: { "tnum": 1 } anchors.horizontalCenter: parent.horizontalCenter }
        Row {
            y: 92; height: 56; spacing: 2; anchors.horizontalCenter: parent.horizontalCenter; opacity: v.state === "held" ? .45 : 1
            Repeater { model: Math.min(160, Math.floor((a.width - 60) / 5))
                Rectangle { required property int index; readonly property real l: v.trail[v.trail.length - parent.children.length + 1 + index] ?? 0; width: 3; radius: 1.5; height: Math.max(3, l * 56); color: a.busy ? Theme.main : Theme.fill2; anchors.verticalCenter: parent.verticalCenter } }
        }
        Row {
            y: 166; spacing: 10; anchors.horizontalCenter: parent.horizontalCenter
            Btn { visible: a.busy; big: true; label: v.state === "held" ? "Go on" : "Pause"; icon: v.state === "held" ? "mic" : "pause"; onClicked: v.hold() }
            Btn { big: true; main: true; label: a.busy ? "Stop and save" : "Record"; icon: a.busy ? "check" : "record"; enabled: v.state !== "finishing"; onClicked: { a.problem = ""; mp.stop(); a.busy ? v.stop() : v.start(a.mic) } }
            Btn { visible: a.busy; big: true; label: "Throw away"; onClicked: leave.shown = true }
            Btn { visible: !a.busy && v.mics.length > 1; big: true; icon: "mic"; label: v.mics.find(m => m.id === a.mic)?.name.slice(0, 24) ?? "Usual microphone"
                onClicked: menu.show([{ name: "Usual microphone", on: !a.mic, go: () => a.mic = "" }, { line: true }].concat(v.mics.map(m => ({ name: m.name, on: m.id === a.mic, go: () => a.mic = m.id })))) }
        }
        T { visible: text !== ""; text: a.problem || (v.mics.length === 0 ? "No microphone was found." : ""); color: Theme.error; y: 219; anchors.horizontalCenter: parent.horizontalCenter }
        Rectangle { width: parent.width; height: 1; color: Theme.fill2; anchors.bottom: parent.bottom }
    }
    ListView {
        id: list
        anchors { fill: parent; topMargin: 258; leftMargin: 14; rightMargin: 14; bottomMargin: 8 } clip: true; spacing: 2; model: a.takes; boundsBehavior: Flickable.StopAtBounds
        delegate: Press {
            id: r
            required property var modelData
            readonly property bool on: a.playing === modelData.path
            readonly property bool going: on && mp.playbackState === MediaPlayer.PlayingState
            width: ListView.view.width; height: on ? 84 : 54; ringInside: true; label: modelData.name
            onClicked: if (a.naming !== modelData.path) a.listen(modelData.path)
            Rectangle { anchors.fill: parent; radius: 9; color: r.on ? Theme.fill2 : r.hovered ? Theme.fill : "transparent" }
            Glyph { name: r.going ? "pause" : "play"; size: 17; x: 16; y: 18 }
            T { visible: a.naming !== r.modelData.path; text: r.modelData.name.replace(/\.[^.]+$/, ""); x: 48; y: 9; width: parent.width - 150; elide: Text.ElideRight; font.weight: Font.Medium }
            T { visible: a.naming !== r.modelData.path; text: r.modelData.size; x: 48; y: 29; quiet: true; font.pixelSize: 13 }
            Field { id: nm; visible: a.naming === r.modelData.path; x: 42; y: 7; width: parent.width - 150; height: 40; label: "New name"; onVisibleChanged: if (visible) { text = r.modelData.name.replace(/\.[^.]+$/, ""); input.selectAll(); forceActiveFocus() }
                Keys.onEscapePressed: a.naming = ""
                onAccepted: { const why = b.rename(r.modelData.path, text.trim() + r.modelData.name.slice(r.modelData.name.lastIndexOf("."))); a.problem = typeof why === "string" ? why : ""; if (r.on) a.playing = ""; a.naming = "" } }
            Row { visible: r.on; x: 48; y: 54; spacing: 10; width: parent.width - 64
                T { text: a.time(mp.position / 1000); font.pixelSize: 13; font.features: { "tnum": 1 } anchors.verticalCenter: parent.verticalCenter }
                Slide { label: "Position"; step: .02; width: parent.width - 110; value: mp.duration ? mp.position / mp.duration : 0; onMoved: p => mp.position = p * mp.duration; anchors.verticalCenter: parent.verticalCenter }
                T { text: a.time(mp.duration / 1000); font.pixelSize: 13; font.features: { "tnum": 1 } anchors.verticalCenter: parent.verticalCenter } }
            Row { spacing: 2; y: 11; anchors { right: parent.right; rightMargin: 10 } visible: r.hovered || r.on || r.activeFocus
                IconBtn { icon: "edit"; label: "Rename"; onClicked: a.naming = r.modelData.path }
                IconBtn { icon: "files"; label: "Show in Files"; onClicked: Shell.reveal(r.modelData.path) }
                IconBtn { icon: "trash"; label: "Move to trash"; onClicked: { if (r.on) { mp.stop(); mp.source = ""; a.playing = "" } if (Files.moveToTrash(r.modelData.path)) Audio.play("trash") } } }
        }
    }
    T { visible: list.count === 0; text: "Your recordings show up here, and in Music, Voice recordings."; quiet: true; anchors.centerIn: list }
    Ask { id: leave; title: "Throw this recording away?"; body: "It can’t be brought back."; yes: "Throw away"; onAnswered: ok => { shown = false; if (ok) v.drop() } }
}
