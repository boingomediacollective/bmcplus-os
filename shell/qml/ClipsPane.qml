import QtQuick
import BMC.System
// What was copied lately, on Windows key and V. Enter puts the chosen one into the app in front.
Glass {
    id: s
    tint: Theme.panel; radius: 18
    width: 460; height: Math.min(parent.height - 120, 620)
    property int at: 0
    readonly property var shown: { const q = look.text.toLowerCase(); return q ? Clips.list.filter(c => c.text.toLowerCase().includes(q) || (c.kind === "picture" && "picture".includes(q))) : Clips.list }
    function show() { look.text = ""; at = 0; look.forceActiveFocus() }
    function take(c) { if (!c) return; Shell.pane = ""; Clips.use(c.id, Pref.clipPaste) }
    function ago(t) { const m = Math.floor((Date.now() - t) / 60000); return m < 1 ? "Just now" : m < 60 ? m + " min ago" : m < 1440 ? Math.floor(m / 60) + " h ago" : Shell.day(new Date(t), true) }
    MouseArea { anchors.fill: parent }
    T { id: head; x: 22; y: 18; text: "Clipboard"; font.pixelSize: 20; font.weight: Font.DemiBold; Accessible.role: Accessible.Heading; Accessible.name: text }
    Btn { visible: Clips.on && Clips.list.some(c => !c.pinned); label: "Clear"; anchors { right: parent.right; rightMargin: 16; verticalCenter: head.verticalCenter } onClicked: Clips.clear() }
    Field {
        id: look
        visible: Clips.on; x: 16; y: 54; width: parent.width - 32; height: 38; big: 14; label: "Search what you copied"; hint: "Search what you copied"
        onTextChanged: s.at = 0
        onAccepted: s.take(s.shown[s.at])
        Keys.onDownPressed: s.at = Math.min(s.at + 1, s.shown.length - 1)
        Keys.onUpPressed: s.at = Math.max(0, s.at - 1)
        Keys.onDeletePressed: e => { if (text) e.accepted = false; else if (s.shown[s.at]) Clips.forget(s.shown[s.at].id) }
    }
    Column {
        visible: !Clips.on || s.shown.length === 0; anchors.centerIn: parent; width: parent.width - 80; spacing: 12
        Glyph { name: "clipboard"; size: 30; anchors.horizontalCenter: parent.horizontalCenter }
        T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter; text: !Clips.on ? "The clipboard history is off." : look.text ? "Nothing matches." : "Words, pictures and files you copy show up here." }
        Btn { visible: !Clips.on; label: "Turn it on"; main: true; anchors.horizontalCenter: parent.horizontalCenter; onClicked: Pref.clips = true }
    }
    ListView {
        visible: Clips.on; clip: true; model: s.shown; currentIndex: s.at; spacing: 4; boundsBehavior: Flickable.StopAtBounds
        anchors { fill: parent; leftMargin: 12; rightMargin: 12; topMargin: 102; bottomMargin: 46 }
        delegate: Press {
            id: c
            required property var modelData
            required property int index
            width: ListView.view.width; height: modelData.kind === "picture" ? 104 : Math.min(84, words.implicitHeight + 38); radius: 10; ringInside: true; activeFocusOnTab: false
            label: (modelData.kind === "picture" ? "Picture" : modelData.text) + ", " + s.ago(modelData.when)
            onClicked: s.take(modelData)
            onHoveredChanged: if (hovered) s.at = index
            Rectangle { anchors.fill: parent; radius: 10; color: s.at === c.index ? Theme.fill2 : Theme.fill }
            Image { visible: c.modelData.kind === "picture"; x: 10; y: 8; width: parent.width - 100; height: 64; source: c.modelData.path ? Desk.fileUrl(c.modelData.path) : ""; sourceSize: Qt.size(640, 160); fillMode: Image.PreserveAspectFit; horizontalAlignment: Image.AlignLeft; asynchronous: true }
            T { id: words; visible: c.modelData.kind !== "picture"; x: 12; y: 9; width: parent.width - 94; text: c.modelData.text + (c.modelData.count > 4 ? " and " + (c.modelData.count - 4) + " more" : ""); wrapMode: Text.WrapAnywhere; maximumLineCount: 2; elide: Text.ElideRight }
            T { x: 12; anchors { bottom: parent.bottom; bottomMargin: 7 } quiet: true; font.pixelSize: 12; text: ({ text: "Words", picture: "Picture", files: c.modelData.count === 1 ? "File" : c.modelData.count + " files" })[c.modelData.kind] + ", " + s.ago(c.modelData.when) }
            Row {
                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } spacing: 2
                component Little: Press { property string icon; property bool lit; width: 32; height: 32; radius: 8; Rectangle { anchors.fill: parent; radius: 8; color: parent.lit ? Theme.on : parent.hovered ? Theme.fill2 : "transparent" } Glyph { name: parent.icon; size: 15; color: parent.lit ? Theme.pickInk : Theme.ink; anchors.centerIn: parent } }
                Little { icon: "pin"; lit: c.modelData.pinned; label: lit ? "Unpin" : "Pin, so it stays"; onClicked: Clips.pin(c.modelData.id, !c.modelData.pinned) }
                Little { icon: "close"; label: "Remove"; onClicked: Clips.forget(c.modelData.id) }
            }
        }
    }
    T { visible: Clips.on; x: 22; anchors { bottom: parent.bottom; bottomMargin: 15 } quiet: true; font.pixelSize: 12; text: "Forgotten when the laptop turns off, unless you pin it." }
}
