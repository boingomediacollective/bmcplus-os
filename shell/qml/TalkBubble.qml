import QtQuick
import BMC.System
import "hub.js" as Words
import "talk.js" as Say
// One message, or the line a call left behind.
Item {
    id: b
    required property var item
    required property var before
    required property int index
    property var page                  // HubTalk
    property bool last: false          // my newest one says how far it got
    readonly property bool mine: item.mine
    readonly property bool day: Say.newDay(item, before)
    readonly property bool joined: Say.joined(item, before)
    readonly property bool lit: page.shown === item.id
    readonly property var all: item.files ?? []
    width: ListView.view.width; height: col.y + col.implicitHeight + (item.call ? 8 : 0)
    HoverHandler { id: hover }

    T { visible: b.day; text: Words.dateText(b.item.at, HubData.now); quiet: true; font.pixelSize: 13; font.weight: Font.Medium; y: 18; anchors.horizontalCenter: parent.horizontalCenter }
    Column {
        id: col
        y: (b.day ? 48 : 0) + (b.joined ? 3 : 14); width: parent.width; spacing: 3
        // A call.
        Row {
            visible: b.item.call !== ""; spacing: 10; anchors.horizontalCenter: parent.horizontalCenter
            Glyph { name: b.item.video ? "video" : "phone-call"; size: 16; color: b.item.call === "missed" && !b.mine ? Theme.error : Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
            T { text: b.item.call ? Say.callLine(b.item, Talk.other.name) : ""; quiet: true; anchors.verticalCenter: parent.verticalCenter }
            T { text: Say.time(b.item.at, Shell.clock24); quiet: true; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
            Btn { visible: b.item.call !== "talked" && !b.mine && !b.item.old && !Talk.call.id && !!Talk.other.on; label: "Call back"; onClicked: Talk.tell("ring", { video: b.item.video }) }
        }
        // What it answers.
        Press {
            visible: !b.item.call && b.item.reply !== ""; x: b.mine ? parent.width - width : 48; width: Math.min(quote.implicitWidth + 30, b.width * .6); height: 26; label: "Answers: " + quote.text; onClicked: b.page.jump(b.item.reply)
            Rectangle { x: 4; width: 2; height: 16; radius: 1; color: Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
            T { id: quote; x: 14; width: parent.width - 18; elide: Text.ElideRight; quiet: true; font.pixelSize: 13; text: b.item.reply ? Say.brief(Talk.messages.find(b.item.reply)) : ""; anchors.verticalCenter: parent.verticalCenter }
        }
        Item {
            visible: !b.item.call; width: parent.width; height: Math.max(sheet.height, 34)
            TalkFace { visible: !b.mine && !b.joined; name: Talk.other.name || "?"; size: 34; x: 2 }
            Rectangle {
                id: sheet
                readonly property real most: Math.min(560, b.width * .72)
                x: b.mine ? parent.width - width : 48; radius: 14; topRightRadius: b.mine && b.joined ? 5 : 14; topLeftRadius: !b.mine && b.joined ? 5 : 14
                color: b.item.gone ? "transparent" : b.mine ? Theme.fill2 : Theme.fill; border.width: b.lit ? 2 : b.item.gone ? 1 : 0; border.color: b.lit ? Theme.on : Theme.ring
                width: inside.width + 24; height: inside.implicitHeight + 18
                Column {
                    id: inside
                    x: 12; y: 9; spacing: 8
                    width: Math.max(words.visible ? words.width : 0, files.visible ? files.width : 0, card.visible ? card.width : 0, foot.width)
                    // Only text of our own making is markup here: Say.rich escapes everything that was written.
                    TextEdit {
                        id: words
                        visible: b.item.text !== "" || b.item.gone; width: Math.min(probe.implicitWidth + 2, sheet.most - 24)
                        text: b.item.gone ? (b.mine ? "You deleted this message" : "This message was deleted") : Say.rich(b.item.text, Theme.light ? "#0b57d0" : "#9fcbff"); textFormat: TextEdit.RichText
                        readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap; color: b.item.gone ? Theme.quiet : Theme.ink; font.family: Theme.font; font.pixelSize: Math.round(15 * Theme.text); selectionColor: "#2168eb"; selectedTextColor: "white"
                        onLinkActivated: l => b.page.app.browse(l)
                        Accessible.role: Accessible.StaticText; Accessible.name: (b.mine ? "You: " : Say.first(Talk.other.name) + ": ") + Say.brief(b.item)
                        HoverHandler { cursorShape: words.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor }
                        T { id: probe; visible: false; text: b.item.gone ? words.getText(0, words.length) : b.item.text; font.pixelSize: 15 }
                    }
                    Column {
                        id: files
                        visible: b.all.length > 0 && !b.item.gone; spacing: 6; width: b.all.some(f => Say.fileKind(f.name) === "picture") ? Math.min(340, sheet.most - 24) : Math.min(300, sheet.most - 24)
                        Repeater { model: b.all; TalkFile { required property var modelData; required property int index; width: files.width; about: modelData; item: b.item; n: index; page: b.page } }
                    }
                    Press {
                        id: card
                        readonly property var it: b.item.card ?? null
                        readonly property var kind: Say.CARDS[it?.page] ?? Say.CARDS.shows
                        visible: !!it && !b.item.gone; width: Math.min(300, sheet.most - 24); height: 56; radius: 10; label: it ? "Open " + it.name : ""; onClicked: b.page.openCard(it)
                        Rectangle { anchors.fill: parent; radius: 10; color: card.hovered ? Theme.fill2 : Theme.fill; border.color: Theme.ring }
                        Glyph { name: card.kind.icon; x: 14; size: 20; anchors.verticalCenter: parent.verticalCenter }
                        Column { x: 46; width: parent.width - 58; anchors.verticalCenter: parent.verticalCenter
                            T { text: card.it?.name ?? ""; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
                            T { text: card.it?.about || card.kind.kind; quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
                    }
                    Item { id: foot; visible: false; width: 0; height: 0 }
                }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: b.page.menuFor(b.item) }
                // Marks sit on the corner of the bubble.
                Row {
                    visible: b.item.mark !== "" || b.item.theirs !== ""; spacing: 4; y: parent.height - 10; anchors { right: b.mine ? undefined : parent.right; left: b.mine ? parent.left : undefined; margins: 10 }
                    Repeater {
                        model: [[b.item.theirs, Talk.other.name], [b.item.mark, "You"]].filter(m => Say.markOf(m[0]))
                        Rectangle { required property var modelData; width: 26; height: 22; radius: 11; color: Theme.solid; border.color: Theme.ring
                            Accessible.role: Accessible.StaticText; Accessible.name: modelData[1] + ": " + Say.markOf(modelData[0]).name
                            Glyph { name: Say.markOf(modelData[0]).icon; size: 13; anchors.centerIn: parent } }
                    }
                }
            }
            // What can be done with it, beside the bubble while the pointer is there.
            Row {
                visible: !b.item.gone && (hover.hovered || answer.activeFocus || more.activeFocus) && !b.page.busyMenu; spacing: 2; x: b.mine ? sheet.x - width - 6 : sheet.x + sheet.width + 6; y: Math.min(sheet.height - 30, 4)
                component Small: Press { id: s; property string icon; solid: true; width: 30; height: 30; Rectangle { anchors.fill: parent; radius: 7; color: s.hovered ? Theme.fill2 : "transparent" } Glyph { name: s.icon; size: 16; color: Theme.quiet; anchors.centerIn: parent } }
                Small { visible: !b.item.old; icon: "smile"; label: "Put a mark on it"; onClicked: b.page.markFor(b.item, this) }
                Small { id: answer; visible: !b.item.old; icon: "reply"; label: "Reply"; onClicked: b.page.answer(b.item) }
                Small { id: more; icon: "more"; label: "More"; onClicked: b.page.menuFor(b.item) }
            }
        }
        T {
            visible: !b.item.call && text !== ""; quiet: true; font.pixelSize: 13; x: b.mine ? parent.width - width - 4 : 52; topPadding: b.item.mark || b.item.theirs ? 10 : 1
            text: [(b.last || hover.hovered) ? Say.time(b.item.at, Shell.clock24) : "", b.item.edited && !b.item.gone ? "Edited" : "", b.last && b.mine ? Say.sent(b.item, Talk.have, Talk.read) : ""].filter(x => x).join(", ")
            height: visible || !b.joined ? implicitHeight : 0
        }
    }
}
