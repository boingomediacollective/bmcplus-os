import QtQuick
import QtQuick.Controls.Basic
import BMC.System
import "hub.js" as Words
// Series, movies and skits on the left, the chosen one on the right.
Item {
    id: s
    property var app
    property string kind: "Shows"
    property string query
    readonly property var list: HubData.series.filter(x => Words.kindOf(x) === kind && Words.matches(query, [x.name, x.category].concat(Words.episodesOf(HubData.episodes, x.id).map(e => e.name))))
    readonly property var show: list.find(x => x.id === app?.chosen) ?? list[0] ?? null
    // Coming from the dashboard, show the right kind of title.
    onAppChanged: { const c = HubData.series.find(x => x.id === app?.chosen); if (c) kind = Words.kindOf(c) }
    Connections { target: s.app ?? null; function onChosenChanged() { const c = HubData.series.find(x => x.id === s.app.chosen); if (c && Words.kindOf(c) !== s.kind) { s.kind = Words.kindOf(c); s.query = "" } } }

    Item {
        id: left
        width: Math.min(300, parent.width * .36); height: parent.height
        Chips { id: kinds; x: 20; y: 16; options: [{ id: "Shows", name: "Series" }, { id: "Movies", name: "Movies" }, { id: "Skits", name: "Skits" }]; value: s.kind; onPicked: id => s.kind = id }
        HubWell { x: 20; y: 58; width: parent.width - 36; hint: "Search titles"; text: s.query; onTyped: s.query = text }
        ListView {
            anchors { fill: parent; topMargin: 108; bottomMargin: 60; leftMargin: 12; rightMargin: 8 } clip: true; model: s.list; ScrollBar.vertical: ScrollBar {}
            delegate: Press {
                id: r
                required property var modelData
                readonly property bool on: s.show?.id === modelData.id
                readonly property var state_: Words.status(modelData, HubData.episodes, HubData.now, Shell.clock24)
                width: ListView.view.width; height: 62; radius: 9; label: modelData.name + ", " + state_.text; ringInside: true; onClicked: s.app.chosen = modelData.id
                Rectangle { anchors.fill: parent; radius: 9; color: r.on ? Theme.fill2 : r.hovered ? Theme.fill : "transparent" }
                HubStill { x: 8; width: 34; height: 48; source: HubData.picture(r.modelData.card_tall_url || r.modelData.cover_url); anchors.verticalCenter: parent.verticalCenter }
                Column { x: 54; width: parent.width - 62; spacing: 3; anchors.verticalCenter: parent.verticalCenter
                    T { text: r.modelData.name; width: parent.width; elide: Text.ElideRight; font.weight: Font.Medium; font.pixelSize: 15 }
                    HubDot { width: parent.width; size: 13; tone: r.state_.tone; text: r.state_.text } }
            }
            T { visible: parent.count === 0; quiet: true; anchors.centerIn: parent; text: s.query ? "Nothing matches." : "Nothing here yet." }
        }
        Btn { x: 20; anchors { bottom: parent.bottom; bottomMargin: 16 } icon: "plus"; label: ({ Shows: "New series", Movies: "New movie", Skits: "New skit" })[s.kind]; onClicked: s.app.edit("title", null, s.kind) }
        Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Theme.fill2 }
    }

    HubPageBody {
        id: d
        visible: !!s.show; app: s.app
        anchors { left: left.right; right: parent.right; top: parent.top; bottom: parent.bottom }
        readonly property var show: s.show ?? ({ id: "", name: "", category: "", description: "" })
        readonly property var eps: Words.episodesOf(HubData.episodes, show.id)
        readonly property bool one: Words.oneVideo(show)
        readonly property var state_: Words.status(show, HubData.episodes, HubData.now, Shell.clock24)
        readonly property bool out: !!(show.published || show.coming_soon || state_.tone === "good")
        readonly property string web: Words.pageOf(show, HubData.episodes, Hub.site)
        onShowChanged: contentY = 0
        HubStill {
            width: parent.width; height: Math.min(200, width * .36); radius: 12; source: HubData.picture(d.show.backdrop_url || d.show.card_wide_url || d.show.cover_url)
        }
        Column {
            width: parent.width; spacing: 6
            T { text: d.show.name; font.pixelSize: 24; font.weight: Font.DemiBold; width: parent.width; wrapMode: Text.WordWrap }
            Row { spacing: 16
                HubDot { tone: d.state_.tone; text: d.state_.text }
                T { quiet: true; text: [d.show.category, d.show.year, d.show.rating].filter(x => x).join(", ") } }
            T { visible: text; text: d.show.description ?? ""; quiet: true; width: Math.min(parent.width, 640); wrapMode: Text.WordWrap; topPadding: 4 }
        }
        Flow {
            width: parent.width; spacing: 8
            Btn { visible: !d.out; label: "Publish"; main: true; onClicked: HubData.publish(d.show, true) }
            Btn { label: "Edit"; icon: "edit"; onClicked: s.app.edit("title", d.show) }
            Btn { visible: !d.one || !d.eps.length; label: d.one ? "Upload its video" : "Upload an episode"; icon: "upload"; onClicked: s.app.edit("upload", null, d.show.id) }
            Btn { visible: !d.one || !d.eps.length; label: "Add from library"; icon: "plus"; onClicked: s.app.edit("episode", null, d.show) }
            Btn { visible: d.web !== ""; label: "See it on the site"; icon: "globe"; onClicked: s.app.browse(d.web) }
            Btn { visible: d.out; label: "Take off the site"; onClicked: s.app.confirm("Take " + d.show.name + " off the site?", "Viewers won’t see it anymore. It stays here, hidden, and you can publish it again.", "Take it off", () => HubData.publish(d.show, false)) }
            Btn { label: "Delete"; icon: "trash"; onClicked: s.app.confirm("Delete " + d.show.name + "?", d.eps.length ? "This also deletes " + Words.many(d.eps.length, "episode") + " from the site. The video files stay in your library." : "It is deleted from the site.", "Delete", () => HubData.remove("series", d.show, d.show.name)) }
        }
        T { text: d.one ? "Video" : Words.many(d.eps.length, "episode"); font.pixelSize: 16; font.weight: Font.DemiBold; topPadding: 6 }
        T { visible: !d.eps.length; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: d.one ? "It has no video yet, so it isn’t on the site." : "No episodes yet. Upload one, or add a video from your library." }
        Column {
            width: parent.width
            Repeater {
                model: d.eps
                Press {
                    id: e
                    required property var modelData
                    required property int index
                    readonly property bool gone: !!modelData.video_key && !!HubData.videos && !HubData.videos.some(v => v.name === modelData.video_key)
                    readonly property var show_: HubData.coming.find(c => c.kind === "Premiere" && c.id === modelData.id)
                    width: parent.width; height: 68; radius: 8; ringInside: true; label: modelData.name; onClicked: s.app.edit("episode", modelData, d.show)
                    Rectangle { visible: e.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
                    Rectangle { anchors { fill: parent; topMargin: 1 } radius: 8; color: e.hovered ? Theme.fill : "transparent" }
                    HubStill { id: still; x: 6; width: 86; height: 48; source: HubData.picture(e.modelData.thumbnail_url); anchors.verticalCenter: parent.verticalCenter }
                    Column {
                        spacing: 4; anchors { left: still.right; leftMargin: 14; right: tools.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        T { text: (d.one ? "" : e.modelData.number + ". ") + e.modelData.name; width: parent.width; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.Medium }
                        HubDot {
                            width: parent.width; size: 13
                            tone: !e.modelData.video_key || e.gone ? "wait" : e.show_ ? (e.show_.on ? "live" : "wait") : e.modelData.published ? "good" : "off"
                            text: (!e.modelData.video_key ? "No video" : e.gone ? "Its video is gone" : e.show_ ? (e.show_.on ? "Premiering now" : "Premieres " + Words.low(Words.when(e.show_.at, HubData.now, Shell.clock24))) : e.modelData.published ? "Published" : "Hidden") + (e.modelData.duration_seconds ? ", " + Words.lengthText(e.modelData.duration_seconds) : "")
                        }
                    }
                    Row {
                        id: tools
                        spacing: 6; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        Btn { visible: !d.one && d.eps.length > 1; enabled: e.index > 0; label: ""; icon: "up"; Accessible.name: "Move up"; onClicked: HubData.reorder(d.show, e.index, e.index - 1) }
                        Btn { visible: !!e.modelData.video_key && !e.show_; label: "Premiere"; onClicked: s.app.edit("premiere", e.modelData) }
                        Btn { label: e.modelData.published ? "Hide" : "Publish"; onClicked: HubData.quick("episodes", e.modelData.id, e.modelData.published ? { published: false, publish_at: null } : { published: true }, e.modelData.name + (e.modelData.published ? " is hidden." : " is published.")) }
                    }
                }
            }
        }
    }
    Column {
        visible: !s.show; spacing: 6; anchors { centerIn: parent; horizontalCenterOffset: left.width / 2 }
        T { text: s.query ? "Nothing matches “" + s.query + "”" : "Nothing here yet"; font.pixelSize: 17; font.weight: Font.DemiBold; anchors.horizontalCenter: parent.horizontalCenter }
        T { visible: !s.query; text: "Upload a video, or make a title first and fill it later."; quiet: true; anchors.horizontalCenter: parent.horizontalCenter }
    }
}
