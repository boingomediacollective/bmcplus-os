import QtQuick
import BMC.System
import "hub.js" as Words
import "health.js" as Health_
// How one laptop is doing and what crashed on it, inside its box on the Laptops page.
Column {
    id: h
    property var laptop
    readonly property var told: (HubData.health ?? []).find(r => r.laptop === laptop.id) ?? null
    readonly property var list: Health_.checks(told?.facts)
    readonly property var bad: list.filter(c => c.tone !== "good")
    readonly property var crashes: (HubData.crashes ?? []).filter(c => c.laptop === laptop.id)
    readonly property var fresh: crashes.filter(c => !c.done_at)
    readonly property var shown: all ? crashes : fresh
    property string open                // health, reports, or nothing
    property bool all: false
    function toggle(what) { open = open === what ? "" : what }
    function done(c, on) { HubData.ask("POST", "rest/v1/rpc/os_crash_done", { laptop: laptop.id, crash: c.id, done: on }, bad => { if (bad) HubData.said(bad, true, null); HubData.loadHealth() }) }
    visible: told !== null || crashes.length > 0
    width: parent ? parent.width : 0; spacing: 6; topPadding: 4
    Flow {
        width: parent.width; spacing: 16
        HubDot { visible: h.list.length > 0 && !h.bad.length; tone: "good"; text: "Healthy" }
        Repeater { model: h.bad; HubDot { required property var modelData; tone: modelData.tone; text: modelData.name + ": " + modelData.value.charAt(0).toLowerCase() + modelData.value.slice(1); width: Math.min(implicitWidth, h.width) } }
        HubDot { visible: h.fresh.length > 0; tone: "wait"; text: h.fresh.length === 1 ? "1 new crash report" : h.fresh.length + " new crash reports" }
    }
    Row {
        spacing: 8; topPadding: 4
        Btn { visible: h.list.length > 0; label: h.open === "health" ? "Hide health" : "Health"; onClicked: h.toggle("health") }
        Btn { visible: h.crashes.length > 0; label: h.open === "reports" ? "Hide reports" : "Crash reports"; onClicked: h.toggle("reports") }
    }
    Column {
        visible: h.open === "health"; width: parent.width
        HealthFacts { facts: h.open === "health" ? h.told?.facts : null }
        T { quiet: true; font.pixelSize: 13; topPadding: 6; width: parent.width; wrapMode: Text.WordWrap; text: h.told ? "As of " + Words.low(Words.ago(h.told.at, HubData.now)) + "." : "" }
    }
    Column {
        visible: h.open === "reports"; width: parent.width
        T { visible: !h.shown.length; quiet: true; topPadding: 6; bottomPadding: 6; text: "All sorted." }
        Repeater {
            model: h.open === "reports" ? h.shown : []
            CrashRow {
                required property var modelData
                row: modelData; laptop: h.laptop.name; when: Words.low(Words.ago(modelData.last_at, HubData.now)) + (modelData.done_at ? ", sorted" : "")
                Btn { label: modelData.done_at ? "Not sorted yet" : "Mark as sorted"; onClicked: h.done(modelData, !modelData.done_at) }
            }
        }
        Btn { visible: h.crashes.length > h.fresh.length; label: h.all ? "Hide the sorted ones" : "Show the sorted ones too"; onClicked: h.all = !h.all }
    }
}
