import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["newScreen", "night", "nightWarm", "nightFrom", "nightTo"]
    property string pick: Screens.list[0]?.name ?? ""
    property bool own: false
    readonly property var it: Screens.list.find(s => s.name === pick) ?? Screens.list[0] ?? null
    readonly property var size: it?.sizes.find(z => z.w === it.width && z.h === it.height) ?? null
    readonly property bool several: Screens.list.length > 1
    readonly property var hours: Array.from({ length: 24 }, (_, i) => ({ id: i, name: Qt.formatTime(new Date(2026, 0, 1, i), Shell.clock24 ? "HH:mm" : "h AP") }))
    Component.onCompleted: Screens.refresh()
    // The screens as they stand beside each other. Drag one, or use the buttons under it.
    Rectangle {
        id: map
        visible: Screens.list.length > 0
        width: parent.width; height: 190; radius: Theme.r(12); color: Theme.fill
        readonly property var on: Screens.list.filter(s => s.on)
        readonly property real wide: Math.max(1, ...on.map(s => s.x + s.w)); readonly property real tall: Math.max(1, ...on.map(s => s.y + s.h))
        readonly property real k: Math.min((width - 60) / wide, (height - 50) / tall, .16)
        Item {
            anchors.centerIn: parent; width: map.wide * map.k; height: map.tall * map.k
            Repeater {
                model: map.on
                Press {
                    id: scr
                    required property var modelData
                    readonly property bool chosen: p.it?.name === modelData.name
                    x: modelData.x * map.k; y: modelData.y * map.k; width: modelData.w * map.k; height: modelData.h * map.k
                    label: modelData.title + (modelData.main ? ", main screen" : ""); onClicked: p.pick = modelData.name
                    Rectangle { anchors { fill: parent; margins: 2 } radius: 7; color: Theme.light ? "#dbe4f3" : "#1b2333"; border.width: scr.chosen ? 3 : 1; border.color: scr.chosen ? Theme.on : Theme.ring; clip: true
                        Column { anchors.centerIn: parent; T { text: scr.modelData.title; font.weight: Font.DemiBold; font.pixelSize: 13; anchors.horizontalCenter: parent.horizontalCenter } T { text: scr.modelData.width + " × " + scr.modelData.height; quiet: true; font.pixelSize: 12; anchors.horizontalCenter: parent.horizontalCenter } }
                        Rectangle { visible: scr.modelData.main; width: parent.width; height: 5; color: Theme.ink; opacity: .7 } }
                }
            }
        }
    }
    Tell { visible: Screens.list.length === 0; text: Screens.ready ? "No screen answered. This can happen in a test window." : "Looking for screens…" }
    Card { visible: p.it !== null; title: p.it?.title ?? "Screen"
        OptChips { visible: p.several && !p.it?.main; title: "Use this screen"; find: "monitor second external mirror extend"; options: [{ id: "on", name: "On its own" }, { id: "same", name: "Same as the main one" }, { id: "off", name: "Off" }]; value: !p.it?.on ? "off" : p.it?.mirrors ? "same" : "on"
            onPicked: id => { const n = p.it.name, m = Screens.list.find(s => s.main); if (id === "off") Screens.setOn(n, false); else { if (!p.it.on) Screens.setOn(n, true); Screens.mirror(n, id === "same" ? m.name : "") } } }
        OptChips { visible: p.several && !!p.it?.on && !p.it?.main && !p.it?.mirrors; title: "It stands"; info: "Seen from the main screen."; find: "arrange position"; options: [{ id: "left", name: "Left" }, { id: "right", name: "Right" }, { id: "above", name: "Above" }, { id: "below", name: "Below" }]; onPicked: id => Screens.place(p.it.name, id) }
        Line { visible: p.several && !!p.it?.on && !p.it?.main; title: "Main screen"; info: "Has the top bar, dock and widgets."; find: "primary"; Btn { label: "Make this the main one"; onClicked: Screens.setMain(p.it.name) } }
        OptPick { visible: !!p.it?.on; title: "Resolution"; info: "Lower makes everything larger and lighter work for the laptop."; find: "screen size pixels 1080p"; value: p.it ? p.it.width + "x" + p.it.height : ""
            options: (p.it?.sizes ?? []).map(z => ({ id: z.w + "x" + z.h, name: z.w + " × " + z.h + (z.best ? "  (best)" : "") })); onPicked: id => { const z = p.it.sizes.find(z => z.w + "x" + z.h === id); Screens.setMode(p.it.name, z.rates[0].id) } }
        OptPick { visible: !!p.it?.on && !!p.size; title: "Refresh rate"; find: "hertz hz 60 120"; value: p.size?.rates.find(r => Math.abs(r.hz - p.it.hz) < .1)?.id; options: (p.size?.rates ?? []).map(r => ({ id: r.id, name: (Math.round(r.hz * 100) / 100) + " Hz" })); onPicked: id => Screens.setMode(p.it.name, id) }
        OptPick { visible: !!p.it?.on; title: "Size of everything"; info: "Text, buttons and windows together."; find: "scale dpi larger bigger zoom"; value: p.it?.scale; options: p.it ? Screens.scales(p.it.width, p.it.height).map(v => ({ id: v, name: Math.round(v * 100) + "%" })) : []; onPicked: id => Screens.setScale(p.it.name, id) }
        OptPick { visible: !!p.it?.on; title: "Turn the screen"; find: "rotate portrait orientation"; value: p.it?.turn; options: [{ id: 0, name: "Normal" }, { id: 90, name: "To the left" }, { id: 180, name: "Upside down" }, { id: 270, name: "To the right" }]; onPicked: id => Screens.turn(p.it.name, id) }
        Line { visible: !!p.it?.on; title: "Another size"; info: "Makes a size the screen didn’t offer. If it can’t show it, the old one comes back after 15 seconds."; find: "custom resolution"; Btn { label: p.own ? "Close" : "Make one"; onClicked: p.own = !p.own } }
        Row {
            visible: p.own && !!p.it?.on; spacing: 8; bottomPadding: 16
            Field { id: cw; label: "Width"; hint: "Width"; numbers: true; width: 96; height: 34; big: 14 }
            T { text: "×"; quiet: true; anchors.verticalCenter: cw.verticalCenter }
            Field { id: ch; label: "Height"; hint: "Height"; numbers: true; width: 96; height: 34; big: 14 }
            Field { id: cr; label: "Refresh rate"; hint: "60"; numbers: true; width: 70; height: 34; big: 14 }
            Btn { label: "Try it"; height: 34; main: true; enabled: parseInt(cw.text) >= 640 && parseInt(ch.text) >= 480; onClicked: Screens.addSize(p.it.name, parseInt(cw.text), parseInt(ch.text), parseInt(cr.text) || 60) }
        }
    }
    Card { title: "Another screen"
        OptPick { title: "When you plug one in"; find: "monitor hdmi projector second"; key: "newScreen"; options: [{ id: "ask", name: "Ask me" }, { id: "extend", name: "Use it for more room" }, { id: "mirror", name: "Show the same picture" }, { id: "only", name: "Use only the new one" }] }
    }
    Card { title: "Light"
        OptSlide { visible: Sys.hasBrightness; title: "Brightness"; from: 1; to: 100; value: Math.round(Sys.brightness * 100); onMoved: v => Sys.brightness = v / 100 }
        Tell { visible: !Sys.hasBrightness; text: "This screen’s brightness can’t be set from here. Use its own buttons." }
        OptChips { title: "Night light"; info: Tune.nightNow ? "On now. Warmer colors are easier on the eyes in the dark." : "Warmer colors are easier on the eyes in the dark."; find: "blue light warm"; key: "night"; options: [{ id: "off", name: "Off" }, { id: "hours", name: "At night" }, { id: "always", name: "Always" }] }
        OptSlide { visible: Pref.night !== "off"; title: "How warm"; key: "nightWarm"; from: 5; to: 100; step: 5 }
        Line { visible: Pref.night === "hours"; title: "Night light hours"; Row { spacing: 8; Pick { width: 110; label: "From"; options: p.hours; value: Pref.nightFrom; onPicked: id => Pref.nightFrom = id } T { text: "to"; quiet: true; anchors.verticalCenter: parent.verticalCenter } Pick { width: 110; label: "Until"; options: p.hours; value: Pref.nightTo; onPicked: id => Pref.nightTo = id } } }
        Line { title: "Turn the screen off now"; info: "Move the pointer or press a key to wake it."; Btn { label: "Turn off"; onClicked: Screens.off() } }
    }
    Card { visible: !!p.it?.on; title: "Color and motion"; info: !p.it?.hasHdr && !p.it?.hasVrr ? "This screen has no HDR and no variable refresh rate." : ""
        OptSwitch { visible: !!p.it?.hasHdr; title: "HDR"; info: "Brighter highlights in films and games made for it."; on: p.it?.hdr ?? false; onFlipped: v => Screens.setHdr(p.it.name, v) }
        OptPick { visible: !!p.it?.hasVrr; title: "Variable refresh rate"; info: "Smoother video and games. Some screens flicker with it."; find: "vrr freesync gsync"; value: p.it?.vrr; options: [{ id: "never", name: "Off" }, { id: "automatic", name: "In full screen" }, { id: "always", name: "Always" }]; onPicked: id => Screens.setVrr(p.it.name, id) }
        Line { title: "Color profile"; info: p.it?.profile ? p.it.profile.split("/").pop() : "None. Add the .icc file your screen or calibrator made."; find: "icc calibrate color accurate"
            Row { spacing: 8; Btn { visible: !!p.it?.profile; label: "Remove"; onClicked: Screens.setProfile(p.it.name, "") } Btn { label: "Choose"; onClicked: p.host.chooseFile("Choose a color profile", [".icc", ".icm"], f => Screens.setProfile(p.it.name, f[0])) } } }
    }
    property var host
}
