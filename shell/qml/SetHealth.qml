import QtQuick
import BMC.System
import "health.js" as Words
import "hub.js" as Hubs
// Settings, Health and reports. The first line answers the question; the rest says why.
Column {
    id: p
    readonly property var now: Health.now
    readonly property var list: Words.checks(now.facts)
    readonly property string mood: !Health.answering ? "gone" : !list.length ? "wait" : Words.mood(list)
    readonly property int bad: list.filter(c => c.tone !== "good").length
    readonly property var sends: now.sends ?? ({ reports: true, health: true })
    readonly property var reports: now.reports ?? []
    width: parent ? parent.width : 0
    Component.onCompleted: Health.looking = true
    Component.onDestruction: Health.looking = false

    Item {
        width: parent.width; height: Math.max(56, words.implicitHeight)
        Glyph { id: sign; name: p.mood === "good" ? "check" : p.mood === "live" ? "info" : "laptop"; size: 44; color: p.mood === "live" ? Theme.error : p.mood === "good" ? Theme.good : Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
        Column {
            id: words
            anchors { left: sign.right; leftMargin: 16; right: parent.right; verticalCenter: parent.verticalCenter } spacing: 3
            T { width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 18; font.weight: Font.DemiBold; text: ({ gone: "The health check isn’t answering", wait: Health.now.facts ? "Checking this laptop…" : "", good: "This laptop is doing well" })[p.mood] ?? (p.bad === 1 ? "One thing needs attention" : p.bad + " things need attention") }
            T { width: parent.width; wrapMode: Text.WordWrap; quiet: true; font.pixelSize: 13; visible: text; text: p.mood === "gone" ? "It starts again by itself. If this stays, restart the laptop." : "" }
        }
    }
    Card { visible: p.list.length > 0; title: "This laptop"; find: "battery health wear drive disk life space memory temperature heat"
        HealthFacts { facts: p.now.facts } }
    Card { visible: Health.answering; title: "What went wrong lately"; find: "crash report error freeze"
        Tell { visible: p.reports.length === 0; text: "Nothing. No program has crashed." }
        Repeater { model: p.reports.slice(0, 20)
            CrashRow { required property var modelData; row: modelData; when: Hubs.when(modelData.last * 1000, Date.now(), Shell.clock24) } } }
    Card { visible: Health.answering; title: "Sent to the founders"
        info: !p.sends.reports && !p.sends.health ? "Nothing is sent." : !p.now.known ? "Nothing is sent yet, because BMC+ doesn’t have this laptop on its list. Once it does, this starts by itself." : "BMC Hub shows it on the Laptops page. " + (p.now.sent ? "Last sent " + Hubs.low(Hubs.when(p.now.sent * 1000, Date.now(), Shell.clock24)) + "." : "")
        OptSwitch { title: "Crash reports"; info: "Everything in a report is shown above when you open it. Never your files, what you typed, or what was on screen."; find: "send founders"; on: p.sends.reports; onFlipped: v => Health.setSends("reports", v) }
        OptSwitch { title: "This laptop’s health"; info: "The lines under This laptop, every half hour."; find: "send founders"; on: p.sends.health; onFlipped: v => Health.setSends("health", v) }
    }
}
