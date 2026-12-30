import QtQuick
import BMC.System
// Calendar: your own events, with BMC+ lives and premieres next to them.
FocusScope {
    id: a
    property string view: Desk.load("calView", "month")
    onViewChanged: Desk.save("calView", view)
    property date at: new Date()        // the day that is picked
    property date now: new Date()
    property var form: null             // the event being written
    property var seen: null             // the event being looked at
    property string problem
    readonly property string title: "Calendar"
    readonly property int first: 0      // weeks start on Sunday
    focus: true
    Timer { interval: 30000; running: true; repeat: true; onTriggered: a.now = new Date() }
    readonly property var colors: ({ "": "#5aa2ff", blue: "#5aa2ff", green: "#4cc38a", gold: "#e8b04a", purple: "#a78bfa", pink: "#f07ab0", red: "#ff5a6b" })
    function show(file) { problem = Dates.bringIn(file); Shell.notify("calendar", "Calendar", problem || Dates.brought + (Dates.brought === 1 ? " event added." : " events added.")); problem = "" }

    Loader { id: bmc; source: Shell.app("hub")?.page ? "CalendarBmc.qml" : "" }
    readonly property var live: bmc.item?.list ?? []

    function day(d, n) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n) }
    function key(d) { return Qt.formatDate(d, "yyyyMMdd") }
    function time(d) { return Qt.formatTime(d, Shell.clock24 ? "HH:mm" : d.getMinutes() ? "h:mm AP" : "h AP") }
    readonly property date start: view === "month" ? day(new Date(at.getFullYear(), at.getMonth(), 1), -((new Date(at.getFullYear(), at.getMonth(), 1).getDay() - first + 7) % 7)) : day(at, -((at.getDay() - first + 7) % 7))
    readonly property int span: view === "month" ? 42 : 7
    readonly property var events: (Dates.edition, Dates.between(start, day(start, span - 1)).concat(live.filter(e => e.from >= start && e.from < day(start, span))))
    // day -> its events. One that lasts longer is on every day it touches.
    readonly property var byDay: {
        const out = {}
        for (const e of events) {
            const last = !e.whole && e.to > e.from ? new Date(e.to.getTime() - 1) : e.to
            for (let d = day(e.from, 0), n = 0; d <= last && n < 62; d = day(d, 1), n++) (out[key(d)] = out[key(d)] || []).push(e)
        }
        for (const k in out) out[k].sort((x, y) => x.whole !== y.whole ? (x.whole ? -1 : 1) : x.from - y.from)
        return out
    }
    function move(n) { if (view === "month") { const d = new Date(at.getFullYear(), at.getMonth() + n, 1); at = new Date(d.getFullYear(), d.getMonth(), Math.min(at.getDate(), new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate())) } else at = day(at, 7 * n) }
    function fresh(d, h) {
        const n = new Date(), hour = h ?? (key(d) === key(n) ? Math.min(23, n.getHours() + 1) : 9)
        form = { id: "", title: "", place: "", notes: "", whole: false, color: "", repeat: "", remind: 15, from: new Date(d.getFullYear(), d.getMonth(), d.getDate(), hour), to: new Date(d.getFullYear(), d.getMonth(), d.getDate(), hour + 1) }
    }
    function words(e) {
        const d = x => Qt.formatDate(x, "ddd, MMM d")
        if (e.whole) return d(e.from) + (key(e.from) !== key(e.to) ? " to " + d(e.to) : "") + ", all day"
        return d(e.from) + ", " + time(e.from) + " to " + (key(e.from) !== key(e.to) ? d(e.to) + ", " : "") + time(e.to)
    }
    readonly property var repeats: [{ id: "", name: "Never" }, { id: "day", name: "Daily" }, { id: "weekdays", name: "Weekdays" }, { id: "week", name: "Weekly" }, { id: "month", name: "Monthly" }, { id: "year", name: "Yearly" }]
    readonly property var reminds: [{ id: "-1", name: "None" }, { id: "0", name: "On time" }, { id: "15", name: "15 min" }, { id: "60", name: "1 hour" }, { id: "1440", name: "1 day" }]
    Keys.onLeftPressed: at = day(at, -1)
    Keys.onRightPressed: at = day(at, 1)
    Keys.onUpPressed: at = day(at, -7)
    Keys.onDownPressed: at = day(at, 7)
    Keys.onReturnPressed: fresh(at)
    Shortcut { sequence: "Ctrl+N"; enabled: !a.form; onActivated: a.fresh(a.at) }

    // Top line
    Row {
        x: 14; y: 11; spacing: 4
        Btn { label: "Today"; onClicked: a.at = new Date() }
        IconBtn { icon: "back"; label: "Earlier"; onClicked: a.move(-1) }
        IconBtn { icon: "next"; label: "Later"; onClicked: a.move(1) }
        T { text: Qt.formatDate(a.at, "MMMM yyyy"); font.pixelSize: 19; font.weight: Font.DemiBold; font.letterSpacing: -.3; leftPadding: 8; anchors.verticalCenter: parent.verticalCenter }
    }
    Row {
        y: 11; spacing: 8; anchors { right: parent.right; rightMargin: 14 }
        Chips { visible: a.width > 640; options: [{ id: "week", name: "Week" }, { id: "month", name: "Month" }]; value: a.view; onPicked: id => a.view = id; anchors.verticalCenter: parent.verticalCenter }
        Btn { label: "New event"; icon: "plus"; main: true; onClicked: a.fresh(a.at) }
    }
    Rectangle { y: 54; width: parent.width; height: 1; color: Theme.fill2 }

    component Tag: Rectangle {
        id: tag
        required property var e
        property date on
        readonly property color tint: a.colors[e.color] ?? a.colors[""]
        height: 19; radius: 5; color: Qt.alpha(tint, e.whole || hv.hovered ? .42 : .2); clip: true
        Rectangle { width: 3; height: parent.height; color: tag.tint }
        T { x: 8; width: parent.width - 10; text: (tag.e.whole || a.key(tag.e.from) !== a.key(tag.on) ? "" : a.time(tag.e.from) + " ") + tag.e.title; font.pixelSize: 12; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
        HoverHandler { id: hv }
        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { a.at = tag.on; a.seen = tag.e } }
        Accessible.role: Accessible.Button; Accessible.name: tag.e.title
    }

    // Days of the week
    Row {
        id: names
        y: 60; x: a.view === "week" ? 52 : 0; width: main.width - x
        Repeater { model: 7
            Item { required property int index; readonly property date d: a.day(a.start, index); width: names.width / 7; height: a.view === "week" ? 44 : 24
                T { text: Qt.formatDate(parent.d, "ddd"); quiet: true; font.pixelSize: 12; anchors.horizontalCenter: parent.horizontalCenter; y: 4 }
                Rectangle { visible: a.view === "week"; width: 24; height: 24; radius: 12; y: 20; anchors.horizontalCenter: parent.horizontalCenter; color: a.key(parent.d) === a.key(a.now) ? Theme.on : a.key(parent.d) === a.key(a.at) ? Theme.fill2 : "transparent"
                    T { text: parent.parent.d.getDate(); font.weight: Font.DemiBold; color: a.key(parent.parent.d) === a.key(a.now) ? Theme.pickInk : Theme.ink; anchors.centerIn: parent }
                    TapHandler { onTapped: a.at = parent.parent.d } } } }
    }
    Item {
        id: main
        anchors { left: parent.left; right: list.visible ? list.left : parent.right; top: parent.top; topMargin: a.view === "week" ? 106 : 86; bottom: parent.bottom }

        // Month
        Grid {
            visible: a.view === "month"; anchors.fill: parent; columns: 7
            Repeater {
                model: 42
                Rectangle {
                    id: c
                    required property int index
                    readonly property date d: a.day(a.start, index)
                    readonly property bool on: a.key(d) === a.key(a.at)
                    readonly property bool today: a.key(d) === a.key(a.now)
                    readonly property var l: a.byDay[a.key(d)] ?? []
                    readonly property int fits: Math.max(0, Math.floor((height - 34) / 21))
                    width: main.width / 7; height: main.height / 6; color: on ? Theme.fill2 : dh.hovered ? Theme.fill : "transparent"; border.width: 0; clip: true
                    Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
                    Rectangle { visible: c.index % 7 > 0; width: 1; height: parent.height; color: Theme.fill2 }
                    HoverHandler { id: dh }
                    TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { a.at = c.d; a.forceActiveFocus() } onDoubleTapped: a.fresh(c.d) }
                    Rectangle { x: 5; y: 5; width: 22; height: 22; radius: 11; color: c.today ? Theme.on : "transparent"
                        T { text: c.d.getDate(); font.pixelSize: 13; font.weight: c.today || c.on ? Font.DemiBold : Font.Normal; color: c.today ? Theme.pickInk : c.d.getMonth() === a.at.getMonth() ? Theme.ink : Theme.quiet; opacity: c.d.getMonth() === a.at.getMonth() ? 1 : .55; anchors.centerIn: parent } }
                    Column { x: 4; y: 30; width: parent.width - 8; spacing: 2
                        Repeater { model: c.l.slice(0, c.l.length > c.fits ? Math.max(0, c.fits - 1) : c.fits); Tag { required property var modelData; e: modelData; on: c.d; width: parent.width } }
                        T { visible: c.l.length > c.fits; text: (c.l.length - Math.max(0, c.fits - 1)) + " more"; quiet: true; font.pixelSize: 12; leftPadding: 4 } }
                    Accessible.role: Accessible.Cell; Accessible.name: Qt.formatDate(d, "dddd, MMMM d") + (l.length ? ", " + l.length + " events" : "")
                }
            }
        }

        // Week
        Column {
            id: longs
            visible: a.view === "week"; x: 52; width: parent.width - 52; spacing: 0
            Row { width: parent.width
                Repeater { model: 7
                    Column { id: lc; required property int index; readonly property date d: a.day(a.start, index); width: longs.width / 7; spacing: 2; bottomPadding: 3; leftPadding: 2
                        Repeater { model: (a.byDay[a.key(lc.d)] ?? []).filter(e => e.whole || e.to - e.from >= 864e5).slice(0, 3); Tag { required property var modelData; e: modelData; on: lc.d; width: lc.width - 4 } } } } }
        }
        Flickable {
            id: week
            visible: a.view === "week"; anchors { fill: parent; topMargin: longs.height } clip: true; contentHeight: 24 * hour; boundsBehavior: Flickable.StopAtBounds
            readonly property int hour: 46
            Component.onCompleted: contentY = 7 * hour
            Rectangle { width: parent.width; height: 1; color: Theme.fill2; y: week.contentY; z: 3 }
            Repeater { model: 24; Item { required property int index; y: index * week.hour; width: week.width; height: week.hour
                Rectangle { x: 52; width: parent.width - 52; height: 1; color: Theme.fill2 }
                T { visible: parent.index > 0; text: a.time(new Date(2000, 0, 1, parent.index)); quiet: true; font.pixelSize: 11; y: -8; width: 44; horizontalAlignment: Text.AlignRight } } }
            Repeater {
                model: 7
                Item {
                    id: wd
                    required property int index
                    readonly property date d: a.day(a.start, index)
                    x: 52 + index * (week.width - 52) / 7; width: (week.width - 52) / 7; height: 24 * week.hour
                    Rectangle { width: 1; height: parent.height; color: Theme.fill2 }
                    TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: a.at = wd.d; onDoubleTapped: p => a.fresh(wd.d, Math.floor(p.position.y / week.hour)) }
                    // Events at the same time share the width.
                    readonly property var laid: {
                        const base = wd.d.getTime(), l = (a.byDay[a.key(wd.d)] ?? []).filter(e => !e.whole && e.to - e.from < 864e5)
                            .map(e => ({ e: e, s: Math.max(0, (e.from.getTime() - base) / 36e5), t: Math.min(24, Math.max((e.to.getTime() - base) / 36e5, (e.from.getTime() - base) / 36e5 + .5)) }))
                        let group = [], end = -1; const out = []
                        const close = () => { const cols = []; for (const g of group) { let i = cols.findIndex(t => t <= g.s); if (i < 0) i = cols.push(0) - 1; cols[i] = g.t; g.col = i } for (const g of group) g.of = cols.length; out.push(...group); group = [] }
                        for (const g of l) { if (group.length && g.s >= end) { close(); end = -1 } group.push(g); end = Math.max(end, g.t) }
                        close(); return out
                    }
                    Repeater {
                        model: wd.laid
                        Rectangle {
                            id: b
                            required property var modelData
                            readonly property color c: a.colors[modelData.e.color] ?? a.colors[""]
                            x: 2 + modelData.col * (wd.width - 4) / modelData.of; width: (wd.width - 4) / modelData.of - 1; y: modelData.s * week.hour + 1; height: (modelData.t - modelData.s) * week.hour - 2; radius: 6; clip: true
                            color: Theme.solid
                            Rectangle { anchors.fill: parent; radius: 6; color: Qt.alpha(b.c, bh.hovered ? .42 : .28) }
                            Rectangle { width: 3; height: parent.height; color: b.c }
                            Column { x: 8; y: 3; width: parent.width - 10
                                T { text: b.modelData.e.title; width: parent.width; elide: Text.ElideRight; font.pixelSize: 12; font.weight: Font.DemiBold }
                                T { visible: b.height > 34; text: a.time(b.modelData.e.from); font.pixelSize: 11; quiet: true } }
                            HoverHandler { id: bh }
                            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { a.at = wd.d; a.seen = b.modelData.e } }
                        }
                    }
                    Rectangle { visible: a.key(wd.d) === a.key(a.now); y: (a.now.getHours() + a.now.getMinutes() / 60) * week.hour; width: parent.width; height: 2; color: Theme.error; Rectangle { width: 8; height: 8; radius: 4; x: -4; y: -3; color: Theme.error } }
                }
            }
        }
    }

    // The picked day
    Rectangle {
        id: list
        visible: a.width > 820; width: 250; color: Theme.fill
        anchors { right: parent.right; top: parent.top; topMargin: 55; bottom: parent.bottom }
        Rectangle { width: 1; height: parent.height; color: Theme.fill2 }
        SearchBox { id: find; x: 14; y: 12; width: parent.width - 28; hint: "Search events" }
        readonly property var rows: find.text.trim() ? (Dates.edition, Dates.find(find.text)) : a.byDay[a.key(a.at)] ?? []
        T { x: 16; y: 60; text: find.text.trim() ? "Found" : a.key(a.at) === a.key(a.now) ? "Today" : Qt.formatDate(a.at, "dddd, MMMM d"); font.pixelSize: 16; font.weight: Font.DemiBold }
        ListView {
            anchors { fill: parent; margins: 14; topMargin: 90; bottomMargin: 56 } clip: true; spacing: 6; model: list.rows; boundsBehavior: Flickable.StopAtBounds
            delegate: Press {
                id: er
                required property var modelData
                width: ListView.view.width; height: ec.implicitHeight + 18; radius: 9; ringInside: true; label: modelData.title
                onClicked: { if (find.text) a.at = modelData.from; a.seen = modelData }
                Rectangle { anchors.fill: parent; radius: 9; color: er.hovered ? Theme.fill2 : Theme.fill }
                Rectangle { x: 9; y: 11; width: 4; height: parent.height - 22; radius: 2; color: a.colors[er.modelData.color] ?? a.colors[""] }
                Column { id: ec; x: 22; y: 9; width: parent.width - 32; spacing: 2
                    T { text: er.modelData.title; width: parent.width; elide: Text.ElideRight; font.weight: Font.Medium }
                    T { text: find.text.trim() ? Qt.formatDate(er.modelData.from, "ddd, MMM d, yyyy") : er.modelData.whole ? "All day" : a.time(er.modelData.from) + " to " + a.time(er.modelData.to); quiet: true; font.pixelSize: 13 }
                    T { visible: text !== ""; text: er.modelData.place; quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
            }
            T { visible: parent.count === 0; text: find.text.trim() ? "Nothing found." : "Nothing planned."; quiet: true; x: 2; y: 4 }
        }
        Row { x: 14; spacing: 6; anchors { bottom: parent.bottom; bottomMargin: 14 }
            Btn { label: "Save a copy"; onClicked: { const p = Files.freshPath(Desk.home + "/Documents", "Calendar.ics"), why = Dates.sendOut(p); Shell.notify("calendar", "Calendar", why || "Saved in Documents. Google, Apple and Outlook calendars can open it.", why ? [] : [{ name: "Show in Files", go: () => Shell.reveal(p) }]) } } }
    }

    // One event
    Sheet {
        shown: a.seen !== null; title: a.seen?.title ?? ""; wide: 400; onGone: a.seen = null
        T { text: a.seen ? a.words(a.seen) : ""; width: parent.width; wrapMode: Text.WordWrap }
        T { visible: !!a.seen?.repeat; text: a.seen?.repeat === "other" ? "Repeats" : "Repeats " + (a.repeats.find(r => r.id === a.seen?.repeat)?.name.toLowerCase() ?? "") + (a.seen?.until && !isNaN(a.seen.until) ? ", until " + Qt.formatDate(a.seen.until, "MMM d, yyyy") : ""); quiet: true }
        T { visible: !!a.seen?.place; text: a.seen?.place ?? ""; quiet: true; width: parent.width; wrapMode: Text.Wrap }
        T { visible: !!a.seen?.notes; text: a.seen?.notes ?? ""; width: parent.width; wrapMode: Text.Wrap }
        T { visible: !!a.seen?.bmc; text: "This comes from bmcplus.tv. Change it in BMC Hub."; quiet: true; width: parent.width; wrapMode: Text.WordWrap }
        buttons: [
            Btn { visible: !!a.seen && !a.seen.bmc && a.seen.repeat !== ""; label: "Skip this one"; onClicked: { Dates.skip(a.seen.id, a.seen.from); a.seen = null } },
            Btn { visible: !!a.seen && !a.seen.bmc; label: a.seen?.repeat ? "Delete all" : "Delete"; onClicked: { Dates.drop(a.seen.id); a.seen = null; Audio.play("trash") } },
            Btn { visible: !!a.seen && !a.seen.bmc; label: "Change"; main: true; onClicked: { const e = Dates.event(a.seen.id); a.seen = null; a.form = e } },
            Btn { visible: !!a.seen?.bmc; label: "Open BMC Hub"; main: true; onClicked: { a.seen = null; Shell.open("hub") } }
        ]
    }

    // A new or changed event
    component Stepper: Row {        // back and forward around a value
        property string text
        property string name
        property int wide: 120
        signal step(int n)
        spacing: 2
        IconBtn { icon: "back"; label: "Earlier " + parent.name; size: 28; onClicked: parent.step(-1) }
        T { text: parent.text; width: parent.wide; horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter: parent.verticalCenter }
        IconBtn { icon: "next"; label: "Later " + parent.name; size: 28; onClicked: parent.step(1) }
        WheelHandler { onWheel: e => parent.step(e.angleDelta.y > 0 ? 1 : -1) }
    }
    Sheet {
        id: f
        property date from
        property date to
        property bool whole
        property string repeat
        property string color
        property int remind: -1
        property var until: undefined
        shown: a.form !== null; wide: 500; title: a.form?.id ? "Change event" : "New event"; problem: a.problem; onGone: { a.form = null; a.problem = "" }
        onShownChanged: if (shown) { const e = a.form; from = e.from; to = e.to; whole = e.whole; repeat = e.repeat; color = e.color; remind = e.remind; until = e.until && !isNaN(e.until) ? e.until : undefined; ti.text = e.title; pl.text = e.place; no.text = e.notes; a.problem = ""; ti.forceActiveFocus() }
        function shift(days, mins) { const gap = to - from; from = new Date(from.getFullYear(), from.getMonth(), from.getDate() + days, from.getHours(), from.getMinutes() + mins); to = new Date(from.getTime() + gap) }
        function end(days, mins) { to = new Date(to.getFullYear(), to.getMonth(), to.getDate() + days, to.getHours(), to.getMinutes() + mins) }
        function save() { a.problem = Dates.put({ id: a.form.id, title: ti.text, place: pl.text, notes: no.text, whole: whole, from: from, to: to, repeat: repeat, color: color, remind: remind, until: until }); if (!a.problem) { a.at = from; a.form = null } }
        Field { id: ti; label: "Event name"; hint: "What is it?"; width: parent.width; height: 44; onAccepted: f.save() }
        Line { first: true; title: "All day"; Switch { label: "All day"; on: f.whole; onFlipped: v => f.whole = v } }
        Line { title: "Starts"
            Row { spacing: 6; Stepper { name: "day"; text: Qt.formatDate(f.from, "ddd, MMM d"); onStep: n => f.shift(n, 0) } Stepper { visible: !f.whole; name: "time"; wide: 74; text: Qt.formatTime(f.from, Shell.clock24 ? "HH:mm" : "h:mm AP"); onStep: n => f.shift(0, 15 * n) } } }
        Line { title: "Ends"
            Row { spacing: 6; Stepper { name: "end day"; text: Qt.formatDate(f.to, "ddd, MMM d"); onStep: n => f.end(n, 0) } Stepper { visible: !f.whole; name: "end time"; wide: 74; text: Qt.formatTime(f.to, Shell.clock24 ? "HH:mm" : "h:mm AP"); onStep: n => f.end(0, 15 * n) } } }
        Column { width: parent.width; spacing: 6; T { text: "Repeats"; font.weight: Font.Medium } Chips { options: f.repeat === "other" ? [{ id: "other", name: "As it is" }].concat(a.repeats) : a.repeats; value: f.repeat; onPicked: id => f.repeat = id } }
        Line { visible: f.repeat !== ""; title: "Until"
            Row { spacing: 6; Stepper { visible: f.until !== undefined; name: "last day"; text: f.until ? Qt.formatDate(f.until, "MMM d, yyyy") : ""; onStep: n => f.until = a.day(f.until, n) } Btn { label: f.until ? "No end" : "Set an end"; onClicked: f.until = f.until ? undefined : new Date(f.from.getFullYear(), f.from.getMonth() + 1, f.from.getDate()) } } }
        Column { width: parent.width; spacing: 6; T { text: "Reminder"; font.weight: Font.Medium } Chips { options: a.reminds.some(r => Number(r.id) === f.remind) ? a.reminds : a.reminds.concat([{ id: "" + f.remind, name: f.remind + " min" }]); value: "" + f.remind; onPicked: id => f.remind = Number(id) } }
        Row { spacing: 8
            T { text: "Color"; font.weight: Font.Medium; width: 52; anchors.verticalCenter: parent.verticalCenter }
            Repeater { model: ["", "green", "gold", "purple", "pink", "red"]; Press { id: dot; required property string modelData; width: 26; height: 26; radius: 13; label: modelData || "blue"; onClicked: f.color = modelData; Rectangle { anchors.fill: parent; radius: 13; color: a.colors[dot.modelData]; border.width: f.color === dot.modelData ? 3 : 0; border.color: Theme.ink } } } }
        Field { id: pl; label: "Place"; hint: "Place"; width: parent.width; height: 44 }
        Rectangle { width: parent.width; height: 86; radius: 11; color: Theme.inputFill; border.width: no.activeFocus ? 2 : 1.5; border.color: no.activeFocus ? "#6ea8ff" : Theme.inputLine; clip: true
            Flickable { anchors { fill: parent; margins: 10 } contentHeight: no.implicitHeight; clip: true; boundsBehavior: Flickable.StopAtBounds
                TextEdit { id: no; width: parent.width; height: Math.max(implicitHeight, 66); wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText; color: Theme.ink; font.family: "Geist"; font.pixelSize: 15; selectByMouse: true; selectionColor: "#2168eb"; selectedTextColor: "white"; Accessible.name: "Notes"; KeyNavigation.priority: KeyNavigation.BeforeItem; KeyNavigation.tab: sv } }
            T { visible: !no.text; text: "Notes"; quiet: true; font.pixelSize: 15; x: 14; y: 10 } }
        buttons: [Btn { label: "Cancel"; onClicked: f.gone() }, Btn { id: sv; label: "Save"; main: true; onClicked: f.save() }]
    }
}
