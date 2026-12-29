import QtQuick
import BMC.System
import "hub.js" as Words
// What is uploading, and every video the site has.
HubPageBody {
    id: u
    property string query
    property bool bin: false
    property int most: 40
    readonly property var loose: Words.unused(HubData)
    readonly property var list: (bin ? HubData.binned : HubData.videos ?? []).filter(v => Words.matches(query, [v.name]))
    Spot { parent: u; radius: 0; act: files => { const v = Files.locals(files).filter(f => Files.kindAt(f) === "video"); if (v.length) u.app.edit("upload", v); else HubData.said("Drop MP4, MOV or M4V videos here.", true, null) } }
    HubHead { title: "Uploads"; Btn { height: 38; label: "New upload"; main: true; onClicked: u.app.edit("upload") } }
    Rectangle {
        visible: HubData.uploads.length > 0; width: parent.width; height: ups.implicitHeight + 34; radius: 12; color: Theme.fill
        Column {
            id: ups
            x: 18; y: 16; width: parent.width - 36; spacing: 16
            Repeater { model: HubData.uploads; HubUpload { required property var modelData; up: modelData; width: parent.width } }
            Btn { visible: HubData.uploads.some(x => x.state === "done"); label: "Clear finished"; onClicked: Hub.clearUploads() }
        }
    }
    T { visible: HubData.uploads.length === 0; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "Drop videos anywhere on this page to upload them. Uploads keep going when you close BMC Hub, as long as the laptop stays on." }
    Item {
        width: parent.width; height: 38
        T { text: u.bin ? "Removed videos" : "Video library"; font.pixelSize: 16; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        Row {
            spacing: 8; anchors.right: parent.right
            Btn { visible: u.bin || HubData.binned.length > 0; height: 38; label: u.bin ? "Back to library" : "Removed (" + HubData.binned.length + ")"; onClicked: u.bin = !u.bin }
            HubWell { width: 220; hint: "Search videos"; text: u.query; onTyped: u.query = text }
        }
    }
    T { visible: !u.list.length; quiet: true; text: HubData.videos === null ? "The library couldn’t be read." : u.query ? "Nothing matches." : u.bin ? "Nothing was removed." : "No videos yet." }
    Column {
        width: parent.width
        Repeater {
            model: u.list.slice(0, u.most)
            Item {
                id: v
                required property var modelData
                required property int index
                readonly property var ep: HubData.episodes.find(e => e.video_key === modelData.name)
                readonly property var trailer: HubData.series.find(x => x.trailer_key === modelData.name)
                width: parent.width; height: 58
                Rectangle { visible: v.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
                HubStill { id: pic; width: 60; height: 34; source: v.ep ? HubData.picture(v.ep.thumbnail_url) : ""; anchors.verticalCenter: parent.verticalCenter }
                Column {
                    spacing: 2; anchors { left: pic.right; leftMargin: 14; right: tools.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    T { text: Words.titleOf(v.modelData.name); width: parent.width; elide: Text.ElideMiddle; font.weight: Font.Medium }
                    T { quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight; text: Words.sizeText(v.modelData.size) + ", " + Words.low(Words.dateText(v.modelData.modified, HubData.now)) + ". " + (v.ep ? "Used by " + Words.videoName(v.ep.id, HubData.series, HubData.episodes) : v.trailer ? "Trailer of " + v.trailer.name : v.modelData.locked ? "Built into the site" : u.bin ? "Removed" : "Not in a show yet") }
                }
                Row {
                    id: tools
                    spacing: 6; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    Btn { visible: u.bin; label: "Put back"; onClicked: HubData.ask("PATCH", "site:video/library", { name: v.modelData.name, restore: true }, bad => { HubData.said(bad || "It’s back in your library.", !!bad, null); HubData.load() }) }
                    Btn { visible: !u.bin && !v.ep && !v.trailer && !v.modelData.locked; label: "Add to a show"; onClicked: u.app.edit("episode", { video_key: v.modelData.name, name: Words.titleOf(v.modelData.name) }) }
                    Btn { visible: !u.bin && !v.modelData.locked; label: ""; icon: "trash"; Accessible.name: "Remove " + Words.titleOf(v.modelData.name)
                        onClicked: u.app.confirm("Remove this video?", v.ep || v.trailer ? "It is in use, and stops playing for viewers. You can put it back from Removed." : "You can put it back from Removed.", "Remove",
                                                 () => HubData.ask("DELETE", "site:video/library?name=" + encodeURIComponent(v.modelData.name), null, bad => { HubData.said(bad || "The video was removed.", !!bad, null); HubData.load() })) }
                }
            }
        }
    }
    Btn { visible: u.list.length > u.most; label: "Show more"; onClicked: u.most += 40 }
}
