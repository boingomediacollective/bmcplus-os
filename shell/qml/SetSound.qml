import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["over100", "alertLevel", "clickSounds", "sounds", "startSound", "mono"]
    Component.onCompleted: Mixer.watching = true
    Component.onDestruction: { Mixer.watching = false; if (Mixer.testing) Mixer.testMic(false) }
    readonly property var out: Mixer.outputs.find(o => o.now)
    readonly property var mic: Mixer.inputs.find(o => o.now)
    property real lean: 0
    Card { title: "Output"
        Tell { visible: Mixer.outputs.length === 0; text: "No speakers or headphones found." }
        OptPick { visible: Mixer.outputs.length > 0; title: "Play through"; find: "speakers headphones device"; options: Mixer.outputs; value: p.out?.id; onPicked: id => Mixer.use(id) }
        OptSlide { visible: !!p.out; title: "Volume"; from: 0; to: Pref.over100 ? 150 : 100; step: 1; value: p.out?.muted ? 0 : Math.round((p.out?.volume ?? 0) * 100); onMoved: v => { Mixer.setMuted(p.out.id, false); Mixer.setVolume(p.out.id, v / 100); Audio.refresh() } }
        OptSwitch { visible: !!p.out; title: "Mute"; on: p.out?.muted ?? false; onFlipped: v => { Mixer.setMuted(p.out.id, v); Audio.refresh() } }
        OptSlide { visible: !!p.out; title: "Balance"; info: "Left or right side louder."; from: -100; to: 100; step: 10; value: p.lean; say: v => v === 0 ? "Middle" : (v < 0 ? "Left " : "Right ") + Math.abs(v); onMoved: v => { p.lean = v; Mixer.balance(p.out.id, v / 100) } }
        OptSwitch { title: "Allow louder than 100%"; info: "Can sound rough, and can be hard on small speakers."; find: "boost amplify"; key: "over100" }
        Line { visible: !!p.out; title: "Test"; info: "Plays a short sound."; Btn { label: "Play"; onClicked: Mixer.testSound() } }
    }
    Card { title: "Microphone"
        Tell { visible: Mixer.inputs.length === 0; text: "No microphone found." }
        OptPick { visible: Mixer.inputs.length > 0; title: "Record from"; find: "input device"; options: Mixer.inputs; value: p.mic?.id; onPicked: id => Mixer.use(id) }
        OptSlide { visible: !!p.mic; title: "Microphone level"; from: 0; to: 150; value: Math.round((p.mic?.volume ?? 0) * 100); onMoved: v => Mixer.setVolume(p.mic.id, v / 100) }
        OptSwitch { visible: !!p.mic; title: "Mute the microphone"; info: "For every app."; on: p.mic?.muted ?? false; onFlipped: v => Mixer.setMuted(p.mic.id, v) }
        Line { visible: !!p.mic; title: "Try it"; info: Mixer.testing ? "Say something. Nothing is saved." : "Shows how loud you come in."
            Row { spacing: 12; Rectangle { visible: Mixer.testing; width: 160; height: 8; radius: 4; color: Theme.fill2; anchors.verticalCenter: parent.verticalCenter; Rectangle { height: 8; radius: 4; width: Math.max(4, 160 * Mixer.level); color: Mixer.level > .9 ? "#ff6b7a" : Theme.good } } Btn { label: Mixer.testing ? "Stop" : "Test"; onClicked: Mixer.testMic(!Mixer.testing) } } }
    }
    Card { title: "Volume for each app"
        Tell { visible: Mixer.apps.length === 0; text: "Apps show up here while they play or record." }
        Repeater { model: Mixer.apps
            Line { id: a; required property var modelData; title: modelData.name; info: modelData.records ? "Uses the microphone" : ""
                Row { spacing: 10; Slide { width: 180; wheels: false; label: "Volume of " + a.title; value: Math.min(1, a.modelData.volume); onMoved: v => Mixer.setVolume(a.modelData.id, v) } Btn { icon: a.modelData.muted ? "mute" : "sound"; label: ""; Accessible.name: a.modelData.muted ? "Unmute " + a.title : "Mute " + a.title; onClicked: Mixer.setMuted(a.modelData.id, !a.modelData.muted) } } } }
    }
    Card { title: "bmcOS sounds"
        OptSwitch { title: "bmcOS sounds"; info: "Soft sounds for locking, notifications and the trash. Silent while recording."; on: Shell.sounds; onFlipped: v => Shell.sounds = v }
        OptSlide { visible: Shell.sounds; title: "How loud"; key: "alertLevel"; from: 0; to: 100; step: 5 }
        OptSwitch { visible: Shell.sounds; title: "Click sounds"; key: "clickSounds" }
        OptSwitch { title: "Startup sound"; info: "Plays once when bmcOS starts."; on: Shell.startSound; onFlipped: v => Shell.startSound = v }
        Line { title: "Hear the startup sound"; Btn { label: "Listen"; onClicked: Audio.play("startup") } }
        OptSwitch { title: "Both sides the same"; info: "Mono sound, for one earbud or hearing on one side."; find: "mono accessibility"; on: Pref.mono; onFlipped: v => { Pref.mono = v; Mixer.setMono(v) } }
    }
    Card { title: "For recording and editing"; info: "Now " + (Mixer.rate ? (Mixer.rate / 1000) + " kHz, " + Mixer.buffer + " samples" : "resting") + ". A shorter buffer gives less delay in audio apps, and needs more of the processor."
        OptPick { title: "Sample rate"; options: [{ id: 0, name: "Automatic" }, { id: 44100, name: "44.1 kHz" }, { id: 48000, name: "48 kHz" }, { id: 88200, name: "88.2 kHz" }, { id: 96000, name: "96 kHz" }]; value: Pref.rate; onPicked: id => { Pref.rate = id; Mixer.setRate(id) } }
        OptPick { title: "Buffer"; find: "latency delay"; options: [{ id: 0, name: "Automatic" }, { id: 64, name: "64" }, { id: 128, name: "128" }, { id: 256, name: "256" }, { id: 512, name: "512" }, { id: 1024, name: "1024" }, { id: 2048, name: "2048" }]; value: Pref.buffer; onPicked: id => { Pref.buffer = id; Mixer.setBuffer(id) } }
        Repeater { model: Mixer.cards.filter(c => c.profiles.length > 1)
            OptPick { required property var modelData; title: modelData.name; info: "What this sound card does."; options: modelData.profiles.map(f => ({ id: f.index, name: f.name })); value: modelData.profile; onPicked: id => Mixer.setProfile(modelData.id, id) } }
    }
}
