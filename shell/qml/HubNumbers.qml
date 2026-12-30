import QtQuick
import "hub.js" as Words
// How BMC+ is watched, and everything that was changed lately. Totals only, never who watched what.
HubPageBody {
    id: p
    property var app
    property string span: "7"
    property bool every: false
    readonly property var days: Words.week(HubData.daily, HubData.now, Number(span))
    readonly property var best: Words.topViews(HubData.daily, Number(span), HubData.now).slice(0, 8)
    readonly property var rows: Words.watched(HubData.watched, HubData.series, HubData.episodes)
    readonly property real hours: HubData.watched.reduce((n, r) => n + r.seconds, 0) / 3600
    HubHead { title: "Viewers"; Chips { value: p.span; options: [{ id: "7", name: "7 days" }, { id: "30", name: "30 days" }]; onPicked: id => p.span = id; anchors.verticalCenter: parent.verticalCenter } }
    component Card: Rectangle {
        property string name
        property string side
        default property alias content: inside.data
        width: parent.width; height: inside.implicitHeight + 64; radius: 12; color: Theme.fill
        T { text: parent.name; x: 18; y: 16; font.pixelSize: 15; font.weight: Font.DemiBold }
        T { text: parent.side; quiet: true; y: 17; anchors { right: parent.right; rightMargin: 18 } }
        Column { id: inside; x: 18; y: 46; width: parent.width - 36 }
    }
    Card { name: "Views"; side: Words.weekSide(p.days); HubViews { width: parent.width; days: p.days } }
    T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 13; text: "A view is one signed-in person watching one video on one day. " + Words.many(HubData.totals.accounts, "account") + " in total, " + HubData.totals.watched_this_week + " watched this week, " + p.hours.toFixed(1) + " hours watched since the start." }
    Card {
        name: "Most views"; side: "Last " + p.span + " days"
        T { visible: !p.best.length; quiet: true; bottomPadding: 6; text: "No views counted yet." }
        Repeater { model: p.best; Item { id: b; required property var modelData; width: parent.width; height: 34
            T { text: Words.videoName(b.modelData.id, HubData.series, HubData.episodes); width: parent.width * .5; elide: Text.ElideRight; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
            Rectangle { x: parent.width * .52; width: Math.max(4, parent.width * .36 * b.modelData.views / p.best[0].views); height: 8; radius: 4; color: Theme.main; anchors.verticalCenter: parent.verticalCenter }
            T { text: b.modelData.views; anchors { right: parent.right; verticalCenter: parent.verticalCenter } } } }
    }
    Card {
        name: "Every video"; side: "Since the start"
        T { visible: !p.rows.length; quiet: true; bottomPadding: 6; text: "Nobody has watched anything yet." }
        Item { visible: p.rows.length > 0; width: parent.width; height: 26; T { text: "Title"; quiet: true } T { text: "Viewers"; quiet: true; x: parent.width * .55 } T { text: "Finished"; quiet: true; x: parent.width * .7 } T { text: "Hours"; quiet: true; anchors.right: parent.right } }
        Repeater { model: p.every ? p.rows : p.rows.slice(0, 8); Item { id: v; required property var modelData; width: parent.width; height: 38
            Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
            T { text: v.modelData.name; width: parent.width * .53; elide: Text.ElideRight; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
            T { text: v.modelData.viewers; x: parent.width * .55; anchors.verticalCenter: parent.verticalCenter }
            T { text: Math.round(v.modelData.finished * 100) + "%"; x: parent.width * .7; anchors.verticalCenter: parent.verticalCenter }
            T { text: v.modelData.hours.toFixed(1); anchors { right: parent.right; verticalCenter: parent.verticalCenter } } } }
        Btn { visible: p.rows.length > 8; label: p.every ? "Show fewer" : "Show all " + p.rows.length; onClicked: p.every = !p.every }
    }
    Card {
        name: "Latest changes"
        T { visible: !HubData.log.length; quiet: true; bottomPadding: 6; text: "No changes yet." }
        Repeater { model: HubData.log; Item { id: c; required property var modelData; width: parent.width; height: 32
            T { text: Words.change(c.modelData); width: parent.width - 140; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
            T { text: Words.ago(c.modelData.at, HubData.now); quiet: true; font.pixelSize: 13; anchors { right: parent.right; verticalCenter: parent.verticalCenter } } } }
    }
}
