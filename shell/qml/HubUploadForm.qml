import QtQuick
import BMC.System
import "hub.js" as Words
// New upload: the videos, where they go, and what happens once they are there.
HubSheet {
    id: f
    property var app
    property var files: []
    property string into
    readonly property bool many: files.length > 1
    readonly property bool fresh: ["Movies", "Skits", "Shows"].includes(to.value)
    title: "New upload"; yes: "Upload"
    fits: files.length > 0 && (to.value === "keep" || (many ? !fresh || to.value === "Shows" : true) && (many && !fresh || name.text.trim() !== "")) && (after.value !== "premiere" || when.at > Date.now())
    function add(list) { files = files.concat(list.filter(x => !files.includes(x))); dirty = true; if (files.length === 1 && !name.text) name.text = Words.titleOf(files[0]) }
    onFilesChanged: if (files.length === 1 && name && !name.text) name.text = Words.titleOf(files[0])
    Component.onCompleted: if (files.length === 1) name.text = Words.titleOf(files[0])
    Rectangle {
        width: parent.width; height: fl.implicitHeight + 28; radius: 12; color: Theme.fill; border.color: Theme.ring
        Column {
            id: fl
            x: 14; y: 14; width: parent.width - 28; spacing: 8
            T { visible: !f.files.length; text: "Drop videos here, or choose them. MP4, MOV or M4V, up to 8 GB each."; quiet: true; width: parent.width; wrapMode: Text.WordWrap }
            Repeater { model: f.files; Item { id: it; required property string modelData; width: parent.width; height: 32
                T { text: it.modelData.split("/").pop(); width: parent.width - 130; elide: Text.ElideMiddle; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                T { text: Words.sizeText(Hub.fileSize(it.modelData)); quiet: true; anchors { right: x.left; rightMargin: 10; verticalCenter: parent.verticalCenter } }
                Btn { id: x; label: ""; icon: "close"; Accessible.name: "Take out"; anchors.right: parent.right; onClicked: f.files = f.files.filter(p => p !== it.modelData) } } }
            Btn { label: f.files.length ? "Add more" : "Choose videos"; onClicked: f.app.chooser.ask(["video"], true, l => f.add(l)) }
        }
        Spot { radius: 12; act: files => f.add(Files.locals(files).filter(x => Files.kindAt(x) === "video")) }
    }
    HubPick { id: to; label: "Goes to"; value: f.into || "keep"; onPicked: f.dirty = true
        options: [{ id: "keep", name: "My video library only" }, { id: "Movies", name: "A new movie" }, { id: "Skits", name: "A new skit" }, { id: "Shows", name: "A new series" }].concat(HubData.series.filter(s => !Words.oneVideo(s) || !HubData.episodes.some(e => e.series_id === s.id)).map(s => ({ id: s.id, name: s.name }))) }
    HubWell { id: name; visible: to.value !== "keep" && !(f.many && !f.fresh); label: to.value === "Shows" ? "Name of the series" : "Title"; most: 120; onTyped: f.dirty = true }
    HubWell { id: about; visible: to.value !== "keep" && !f.many; label: "Description"; lines: 3; most: 2000; onTyped: f.dirty = true }
    HubPicture { id: pic; visible: to.value !== "keep" && !f.many; label: "Thumbnail"; chooser: f.app.chooser; info: "Leave it empty to use a picture from the video." }
    Column { visible: to.value !== "keep"; width: parent.width; spacing: 6
        T { text: "When it’s uploaded"; font.pixelSize: 13; font.weight: Font.Medium }
        Chips { id: after; value: "hidden"; onPicked: id => { value = id; f.dirty = true } options: [{ id: "hidden", name: "Keep it hidden" }, { id: "publish", name: "Publish it" }].concat(f.many ? [] : [{ id: "premiere", name: "Premiere it" }]) } }
    HubWhen { id: when; visible: to.value !== "keep" && after.value === "premiere"; label: "Premiere starts"; info: at && at <= Date.now() ? "Pick a time that is still ahead." : "Everyone watches it together at this time." }
    onGo: {
        const plan = { series: "", section: "", name: "", description: about.text.trim(), picture: pic.file, after: to.value === "keep" ? "keep" : after.value, at: when.at }
        if (to.value !== "keep") { if (fresh) plan.section = to.value; else plan.series = to.value; if (!many) plan.name = name.text.trim() }
        const start = p => { HubData.upload(files, p); app.go("uploads"); closed() }
        // Several videos for a new series: the series is made first, so they all land in the same one.
        if (plan.section === "Shows") {
            busy = true
            HubData.put("series", "", { name: name.text.trim(), section: "Shows", category: "Culture", description: many ? "" : plan.description, published: plan.after !== "hidden" }, (bad, row) => {
                if (bad) { fail(bad); return }
                HubData.series = HubData.series.concat([row]); busy = false
                start(Object.assign(plan, { series: row.id, section: "", name: "" }))
            })
        } else start(plan)
    }
}
