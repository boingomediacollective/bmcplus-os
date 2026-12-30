import QtQuick
import BMC.System
// Clock: alarms, timers, a stopwatch and other cities.
FocusScope {
    id: a
    property string page: Alarms.ringing.kind === "timer" || Alarms.timers.length ? "timer" : "alarm"
    property var editing: null      // the alarm in the form
    property bool adding: false     // the city search
    property date now: new Date()
    focus: true
    Timer { interval: a.page === "watch" && Alarms.watch.going ? 50 : a.page === "timer" && Alarms.timers.length ? 200 : 1000; running: a.Window.window?.visible ?? false; repeat: true; triggeredOnStart: true; onTriggered: a.now = new Date() }
    readonly property var letters: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    readonly property bool silent: Audio.muted || Audio.volume < .02
    function two(n) { return ("0" + n).slice(-2) }
    function clock(h, m) { return Shell.clock24 ? two(h) + ":" + two(m) : (h % 12 || 12) + ":" + two(m) + (h < 12 ? " AM" : " PM") }
    function days(d) { return !d.length ? "Once" : d.length === 7 ? "Every day" : d.join() === "1,2,3,4,5" ? "Weekdays" : d.join() === "0,6" ? "Weekends" : d.map(i => letters[i]).join(", ") }
    function span(ms) { const s = Math.max(0, Math.ceil(ms / 1000)), h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60; return (h ? h + ":" + two(m) : m) + ":" + two(s % 60) }
    function lapse(ms) { const c = Math.floor(ms / 10), h = Math.floor(c / 360000), m = Math.floor(c / 6000) % 60; return (h ? h + ":" : "") + two(m) + ":" + two(Math.floor(c / 100) % 60) + "." + two(c % 100) }
    function until(at) { const m = Math.max(1, Math.round((at - now.getTime()) / 60000)), d = Math.floor(m / 1440), h = Math.floor(m / 60) % 24; return "In " + (d ? d + (d === 1 ? " day" : " days") + (h ? " " + h + " h" : "") : h ? h + " h" + (m % 60 ? " " + m % 60 + " min" : "") : m + " min") }

    // Turns a number up and down: arrows, the wheel, or typing.
    component Dial: FocusScope {
        id: d
        property int value: 0
        property int most: 59
        property bool bare: false      // 4, not 04
        property string unit
        property bool wrap: true
        signal turned(int v)
        function step(n) { let v = value + n; if (v > most) v = wrap ? 0 : top; if (v < 0) v = wrap ? most : 0; turned(v) }
        width: 84; height: 116; activeFocusOnTab: true
        Accessible.role: Accessible.SpinBox; Accessible.name: unit
        Keys.onUpPressed: step(1)
        Keys.onDownPressed: step(-1)
        property string typed
        onActiveFocusChanged: typed = ""
        Keys.onPressed: e => { if (!/^[0-9]$/.test(e.text)) return; typed = (typed + e.text).slice(-2); if (Number(typed) > most) typed = e.text; turned(Number(typed)) }
        IconBtn { icon: "rise"; label: ""; Accessible.name: "More " + d.unit; activeFocusOnTab: false; anchors.horizontalCenter: parent.horizontalCenter; size: 28; onClicked: d.step(1) }
        Rectangle { y: 30; width: parent.width; height: 56; radius: 11; color: Theme.inputFill; border.width: d.activeFocus ? 2 : 1; border.color: d.activeFocus ? "#6ea8ff" : Theme.inputLine
            T { text: d.bare ? d.value : a.two(d.value); font.pixelSize: 34; font.weight: Font.DemiBold; font.letterSpacing: -.5; anchors.centerIn: parent } }
        TapHandler { onTapped: d.forceActiveFocus() }
        WheelHandler { onWheel: e => d.step(e.angleDelta.y > 0 ? 1 : -1) }
        IconBtn { icon: "less"; label: ""; Accessible.name: "Fewer " + d.unit; activeFocusOnTab: false; y: 88; anchors.horizontalCenter: parent.horizontalCenter; size: 28; onClicked: d.step(-1) }
    }

    Chips {
        id: tabs
        y: 14; anchors.horizontalCenter: parent.horizontalCenter; value: a.page; onPicked: id => a.page = id
        options: [{ id: "alarm", name: "Alarms" }, { id: "timer", name: "Timers" }, { id: "watch", name: "Stopwatch" }, { id: "world", name: "World clock" }]
    }
    Rectangle { y: 58; width: parent.width; height: 1; color: Theme.fill2 }

    Item {
        id: body
        anchors { fill: parent; topMargin: 59 }

        // Alarms
        Item {
            anchors.fill: parent; visible: a.page === "alarm"
            ListView {
                id: al
                anchors { fill: parent; margins: 14; bottomMargin: 62 } clip: true; spacing: 8; model: Alarms.alarms; boundsBehavior: Flickable.StopAtBounds
                delegate: Press {
                    id: r
                    required property var modelData
                    width: ListView.view.width; height: 78; radius: 12; label: a.clock(modelData.hour, modelData.minute) + " " + modelData.name; ringInside: true
                    onClicked: a.editing = modelData
                    Rectangle { anchors.fill: parent; radius: 12; color: r.hovered ? Theme.fill2 : Theme.fill }
                    Column {
                        x: 18; spacing: 1; opacity: r.modelData.on ? 1 : .55; anchors.verticalCenter: parent.verticalCenter
                        T { text: a.clock(r.modelData.hour, r.modelData.minute); font.pixelSize: 27; font.weight: Font.DemiBold; font.letterSpacing: -.6 }
                        T { text: [r.modelData.name, a.days(r.modelData.days), r.modelData.on ? a.until(r.modelData.next) : ""].filter(x => x).join("   "); quiet: true; font.pixelSize: 13; width: r.width - 110; elide: Text.ElideRight }
                    }
                    Switch { label: "Alarm on"; on: r.modelData.on; anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter } onFlipped: v => Alarms.setAlarm(Object.assign({}, r.modelData, { on: v })) }
                }
            }
            Column { visible: al.count === 0; anchors.centerIn: parent; spacing: 6; T { text: "No alarms"; font.pixelSize: 20; font.weight: Font.DemiBold; anchors.horizontalCenter: parent.horizontalCenter } T { text: "They ring with this window closed and when the laptop is locked."; quiet: true } }
            Btn { label: "New alarm"; icon: "plus"; main: true; x: 14; anchors { bottom: parent.bottom; bottomMargin: 16 } onClicked: { const t = new Date(Date.now() + 36e5); a.editing = { id: "", hour: t.getHours(), minute: 0, days: [], name: "", on: true } } }
            Row {
                spacing: 10; anchors { right: parent.right; rightMargin: 16; bottom: parent.bottom; bottomMargin: 20 }
                T { text: a.silent ? "Sound is off, so alarms are silent" : "Wake the laptop from sleep"; color: a.silent ? Theme.error : Theme.quiet; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                Btn { visible: a.silent; label: "Turn on"; anchors.verticalCenter: parent.verticalCenter; onClicked: Audio.volume = Math.max(.5, Audio.volume) }
                Switch { visible: !a.silent; label: "Wake the laptop from sleep"; on: Alarms.wakes; onFlipped: v => Alarms.wakes = v }
            }
        }

        // Timers
        Flickable {
            id: tf
            anchors.fill: parent; visible: a.page === "timer"; clip: true; contentHeight: tc.implicitHeight + 40; boundsBehavior: Flickable.StopAtBounds
            property int h: 0
            property int m: 5
            property int s: 0
            readonly property int total: h * 3600 + m * 60 + s
            Column {
                id: tc
                y: 20; width: parent.width; spacing: 16
                Row { spacing: 10; anchors.horizontalCenter: parent.horizontalCenter
                    component Unit: Column { property alias unit: u.text; default property alias dial: slot.data; spacing: 4; Item { id: slot; width: 84; height: 116 } T { id: u; quiet: true; font.pixelSize: 13; anchors.horizontalCenter: parent.horizontalCenter } }
                    Unit { unit: "Hours"; Dial { unit: "hours"; value: tf.h; most: 23; onTurned: v => tf.h = v } }
                    Unit { unit: "Minutes"; Dial { unit: "minutes"; value: tf.m; onTurned: v => tf.m = v } }
                    Unit { unit: "Seconds"; Dial { unit: "seconds"; value: tf.s; onTurned: v => tf.s = v } }
                }
                Row { spacing: 8; anchors.horizontalCenter: parent.horizontalCenter
                    Repeater { model: [1, 5, 10, 25, 60]; Btn { required property int modelData; label: modelData === 60 ? "1 hour" : modelData + " min"; onClicked: { tf.h = Math.floor(modelData / 60); tf.m = modelData % 60; tf.s = 0 } } }
                }
                Row { spacing: 8; anchors.horizontalCenter: parent.horizontalCenter
                    Field { id: tn; label: "Timer name"; hint: "Name, if you like"; width: 210; height: 44; onAccepted: go.clicked() }
                    Btn { id: go; label: "Start"; icon: "play"; main: true; big: true; enabled: tf.total > 0; onClicked: { Alarms.startTimer(tf.total, tn.text); tn.text = "" } }
                }
                Repeater {
                    model: Alarms.timers.length
                    Rectangle {
                        id: tr
                        required property int index
                        readonly property var t: Alarms.timers[index] ?? ({})
                        readonly property bool going: t.ends !== undefined
                        readonly property real rest: going ? t.ends - a.now.getTime() : t.left ?? 0
                        width: Math.min(460, parent.width - 28); height: 76; radius: 12; color: Theme.fill; anchors.horizontalCenter: parent.horizontalCenter
                        Column { x: 18; anchors.verticalCenter: parent.verticalCenter
                            T { text: a.span(tr.rest); font.pixelSize: 26; font.weight: Font.DemiBold; opacity: tr.going ? 1 : .6 }
                            T { text: (tr.t.name ? tr.t.name + "   " : "") + a.span((tr.t.length ?? 0) * 1000) + " timer"; quiet: true; font.pixelSize: 13; width: tr.width - 130; elide: Text.ElideRight } }
                        Row { spacing: 4; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                            IconBtn { icon: tr.going ? "pause" : "play"; label: tr.going ? "Pause" : "Go on"; onClicked: Alarms.holdTimer(tr.t.id) }
                            IconBtn { icon: "close"; label: "Remove"; onClicked: Alarms.dropTimer(tr.t.id) } }
                        Rectangle { height: 3; radius: 2; anchors { left: parent.left; bottom: parent.bottom; leftMargin: 12 } color: Theme.main; width: (parent.width - 24) * Math.max(0, Math.min(1, tr.rest / Math.max(1, (tr.t.length ?? 1) * 1000))) }
                    }
                }
            }
        }

        // Stopwatch
        Item {
            id: sw
            anchors.fill: parent; visible: a.page === "watch"
            readonly property var w: Alarms.watch
            readonly property real ms: w.held + (w.going ? Math.max(0, a.now.getTime() - w.from) : 0)
            T { id: face; text: a.lapse(sw.ms); y: 34; font.pixelSize: Math.min(68, sw.width / 7.5); font.weight: Font.DemiBold; font.letterSpacing: -1; font.features: { "tnum": 1 } anchors.horizontalCenter: parent.horizontalCenter }
            Row { id: keys; spacing: 8; anchors { top: face.bottom; topMargin: 18; horizontalCenter: parent.horizontalCenter }
                Btn { big: true; label: sw.w.going ? "Lap" : "Reset"; enabled: sw.w.going || sw.ms > 0; onClicked: { sw.w.going ? Alarms.lap() : Alarms.resetWatch(); a.now = new Date() } }
                Btn { big: true; main: true; label: sw.w.going ? "Stop" : "Start"; onClicked: { Alarms.flipWatch(); a.now = new Date() } }
            }
            ListView {
                anchors { top: keys.bottom; topMargin: 22; bottom: parent.bottom; bottomMargin: 12; horizontalCenter: parent.horizontalCenter } width: Math.min(420, parent.width - 28); clip: true
                model: (sw.w.laps ?? []).length
                delegate: Item {
                    required property int index
                    readonly property int n: (sw.w.laps ?? []).length - 1 - index
                    width: ListView.view.width; height: 36
                    Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
                    T { text: "Lap " + (parent.n + 1); quiet: true; x: 8; anchors.verticalCenter: parent.verticalCenter }
                    T { text: a.lapse((sw.w.laps[parent.n] ?? 0) - (parent.n ? sw.w.laps[parent.n - 1] : 0)); font.features: { "tnum": 1 } anchors.centerIn: parent }
                    T { text: a.lapse(sw.w.laps[parent.n] ?? 0); quiet: true; font.features: { "tnum": 1 } anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } }
                }
            }
        }

        // World clock
        Item {
            anchors.fill: parent; visible: a.page === "world"
            ListView {
                id: wl
                anchors { fill: parent; margins: 14; bottomMargin: 62 } clip: true; spacing: 8; model: Alarms.cities; boundsBehavior: Flickable.StopAtBounds
                delegate: Rectangle {
                    id: c
                    required property string modelData
                    readonly property var t: (a.now, Alarms.timeIn(modelData))
                    readonly property real ahead: (t.ahead ?? 0) / 60
                    width: ListView.view.width; height: 70; radius: 12; color: Theme.fill
                    HoverHandler { id: ch }
                    Column { x: 18; spacing: 2; anchors.verticalCenter: parent.verticalCenter
                        T { text: c.t.name ?? ""; font.pixelSize: 17; font.weight: Font.DemiBold }
                        T { text: (Qt.formatDate(c.t.time, "yyyyMMdd") === Qt.formatDate(a.now, "yyyyMMdd") ? "Today" : Qt.formatDate(c.t.time, "dddd")) + ", " + (c.ahead === 0 ? "same time as here" : Math.abs(c.ahead) + (Math.abs(c.ahead) === 1 ? " hour " : " hours ") + (c.ahead > 0 ? "ahead" : "behind")); quiet: true; font.pixelSize: 13 } }
                    T { text: Qt.formatTime(c.t.time, Shell.clock24 ? "HH:mm" : "h:mm AP"); font.pixelSize: 26; font.weight: Font.DemiBold; font.letterSpacing: -.5; anchors { right: parent.right; rightMargin: 56; verticalCenter: parent.verticalCenter } }
                    IconBtn { icon: "close"; label: "Remove " + (c.t.name ?? ""); opacity: ch.hovered || activeFocus ? 1 : .35; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } onClicked: Alarms.cities = Alarms.cities.filter(z => z !== c.modelData) }
                }
            }
            Btn { label: "Add a city"; icon: "plus"; main: true; x: 14; anchors { bottom: parent.bottom; bottomMargin: 16 } onClicked: { a.adding = true; cs.text = ""; cs.forceActiveFocus() } }
        }
    }

    Sheet {
        id: form
        property int hour: 0
        property int minute: 0
        property var days: []
        shown: a.editing !== null; title: a.editing?.id ? "Change alarm" : "New alarm"; onGone: a.editing = null
        onShownChanged: if (shown) { hour = a.editing.hour; minute = a.editing.minute; days = a.editing.days.slice(); nm.text = a.editing.name; hd.forceActiveFocus() }
        Row {
            spacing: 10; anchors.horizontalCenter: parent.horizontalCenter
            Dial { id: hd; unit: "hours"; bare: !Shell.clock24; most: Shell.clock24 ? 23 : 12; value: Shell.clock24 ? form.hour : form.hour % 12 || 12
                function step(n) { form.hour = (form.hour + n + 24) % 24 }
                onTurned: v => form.hour = Shell.clock24 ? v : v % 12 + (form.hour >= 12 ? 12 : 0) }
            T { text: ":"; font.pixelSize: 34; font.weight: Font.DemiBold; y: 36 }
            Dial { unit: "minutes"; value: form.minute; onTurned: v => form.minute = v }
            Chips { visible: !Shell.clock24; y: 43; options: [{ id: "am", name: "AM" }, { id: "pm", name: "PM" }]; value: form.hour < 12 ? "am" : "pm"; onPicked: id => form.hour = form.hour % 12 + (id === "pm" ? 12 : 0) }
        }
        Row {
            spacing: 6; anchors.horizontalCenter: parent.horizontalCenter
            Repeater { model: 7
                Press { id: dy; required property int index; readonly property bool on: form.days.includes(index); width: 44; height: 34; label: a.letters[index]
                    Accessible.role: Accessible.CheckBox; Accessible.checked: on
                    onClicked: form.days = Shell.flip(form.days, index).sort()
                    Rectangle { anchors.fill: parent; radius: 7; color: dy.on ? Theme.on : dy.hovered ? Theme.fill2 : Theme.fill }
                    T { text: dy.label; font.pixelSize: 13; font.weight: Font.Medium; color: dy.on ? Theme.pickInk : Theme.ink; anchors.centerIn: parent } } }
        }
        T { text: form.days.length ? a.days(form.days) : "Rings once. Pick days to repeat it."; quiet: true; font.pixelSize: 13; anchors.horizontalCenter: parent.horizontalCenter }
        Field { id: nm; label: "Alarm name"; hint: "Name, if you like"; width: parent.width; height: 44; onAccepted: ok.clicked() }
        buttons: [
            Btn { visible: !!a.editing?.id; label: "Delete"; onClicked: { Alarms.dropAlarm(a.editing.id); a.editing = null } },
            Btn { label: "Cancel"; onClicked: a.editing = null },
            Btn { id: ok; label: "Save"; main: true; onClicked: { Alarms.setAlarm({ id: a.editing.id, hour: form.hour, minute: form.minute, days: form.days, name: nm.text, on: true }); a.editing = null } }
        ]
    }
    Sheet {
        shown: a.adding; title: "Add a city"; onGone: a.adding = false
        SearchBox { id: cs; width: parent.width; hint: "Los Angeles, London, Tokyo" }
        ListView {
            width: parent.width; height: Math.min(300, a.height - 230); clip: true; model: Alarms.findZones(cs.text)
            delegate: SideTab { required property string modelData; label: modelData.split("/").pop().replace(/_/g, " "); side: modelData.split("/")[0]; onClicked: { Alarms.cities = Alarms.cities.concat([modelData]); a.adding = false } }
            T { visible: cs.text !== "" && parent.count === 0; text: "No city by that name. Try the biggest one near it."; quiet: true; y: 8 }
        }
        buttons: Btn { label: "Cancel"; onClicked: a.adding = false }
    }
}
