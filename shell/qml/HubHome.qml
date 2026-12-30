import QtQuick
import BMC.System
import "hub.js" as Words
// The dashboard. Each founder picks the cards, their order and their width.
HubPageBody {
    id: h
    property var cards: Words.cards(Desk.load("hub/cards", Words.FIRST_CARDS))
    property bool arranging: false
    onCardsChanged: Desk.save("hub/cards", Words.keep(cards))
    function put(id, to) { cards = Words.moved(cards, cards.findIndex(c => c.id === id), to) }

    HubHead {
        title: "Overview"
        Btn { height: 38; label: h.arranging ? "Done" : "Arrange"; icon: h.arranging ? "check" : "grid"; onClicked: h.arranging = !h.arranging }
        Btn { height: 38; label: "New upload"; main: true; onClicked: h.app.edit("upload") }
    }
    Flow {
        visible: h.arranging; width: parent.width; spacing: 8
        T { text: "Drag a card to move it. Turn cards on and off here:"; quiet: true; height: 32; verticalAlignment: Text.AlignVCenter; rightPadding: 6 }
        Repeater {
            model: Words.CARDS
            Btn {
                required property var modelData
                readonly property bool on: h.cards.some(c => c.id === modelData.id)
                label: modelData.name; icon: on ? "check" : "plus"; opacity: on ? 1 : .7
                Accessible.role: Accessible.CheckBox; Accessible.checked: on
                onClicked: h.cards = on ? h.cards.filter(c => c.id !== modelData.id) : h.cards.concat([{ id: modelData.id, name: modelData.name, file: modelData.file ?? "", wide: modelData.wide }])
            }
        }
    }
    T { visible: !h.cards.length; text: "No cards are on. Press Arrange to add some."; quiet: true }
    Flow {
        id: flow
        width: parent.width; spacing: 14
        readonly property bool single: width < 620
        move: Transition { enabled: h.arranging && Theme.full; NumberAnimation { properties: "x,y"; duration: Theme.quick; easing.type: Easing.OutCubic } }
        Repeater {
            id: all
            model: h.cards
            Rectangle {
                id: card
                required property var modelData
                required property int index
                width: modelData.wide || flow.single ? flow.width : Math.floor((flow.width - flow.spacing) / 2)
                // Two halves side by side end at the same line.
                readonly property real own: head.height + inner.implicitHeight + 32
                height: Math.max(own, modelData.wide || flow.single ? 0 : h.arranging ? 0 : mate ? mate.own : 0)
                readonly property var mate: { let i = 0; while (i < h.cards.length) { if (h.cards[i].wide) { if (i === index) return null; i++ } else if (i + 1 < h.cards.length && !h.cards[i + 1].wide) { if (i === index) return all.count > i + 1 ? all.itemAt(i + 1) : null; if (i + 1 === index) return all.itemAt(i); i += 2 } else { if (i === index) return null; i++ } } return null }
                radius: 12; color: drag.active ? Theme.solid : Theme.fill; z: drag.active ? 5 : 0
                border.width: h.arranging ? 1 : 0; border.color: Theme.ring
                transform: Translate { x: drag.active ? drag.activeTranslation.x : 0; y: drag.active ? drag.activeTranslation.y : 0 }
                // The page would take a drag up or down for scrolling, so it holds still while a card is held.
                PointHandler { enabled: h.arranging; onActiveChanged: h.interactive = !active }
                Component.onDestruction: h.interactive = true   // moving a card builds the cards again
                DragHandler {
                    id: drag
                    target: null; enabled: h.arranging; cursorShape: Qt.ClosedHandCursor
                    property point at   // where the pointer was last, since letting go clears it
                    onCentroidChanged: if (active) at = centroid.scenePosition
                    onActiveChanged: {
                        if (active) return
                        const on = flow.mapFromItem(null, at), x = on.x, y = on.y
                        for (let i = 0; i < all.count; i++) { const c = all.itemAt(i); if (c !== card && x >= c.x && x <= c.x + c.width && y >= c.y && y <= c.y + c.height) { h.put(card.modelData.id, i); return } }
                        if (y > flow.height) h.put(card.modelData.id, all.count - 1)
                    }
                }
                Item {
                    id: head
                    x: 18; y: 14; width: parent.width - 36; height: 28
                    T { text: card.modelData.name; font.pixelSize: 15; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                    T { visible: !h.arranging; text: inner.item?.side ?? ""; quiet: true; anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
                    Row {
                        visible: h.arranging; spacing: 6; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        Btn { label: ""; icon: "back"; enabled: card.index > 0; Accessible.name: "Move " + card.modelData.name + " earlier"; onClicked: h.put(card.modelData.id, card.index - 1) }
                        Btn { label: ""; icon: "next"; enabled: card.index < h.cards.length - 1; Accessible.name: "Move " + card.modelData.name + " later"; onClicked: h.put(card.modelData.id, card.index + 1) }
                        Btn { visible: !flow.single; label: card.modelData.wide ? "Half" : "Wide"; onClicked: h.cards = h.cards.map(c => c.id === card.modelData.id ? Object.assign({}, c, { wide: !c.wide }) : c) }
                    }
                }
                Loader { id: inner; x: 18; y: head.height + 18; width: parent.width - 36; enabled: !h.arranging; opacity: h.arranging ? .5 : 1; readonly property var built: ({ todo: todo, views: views, watch: watch, coming: coming, titles: titles, uploads: uploads, live: live, scripts: scripts, places: places, log: log })[card.modelData.id]
                    Component.onCompleted: { if (built) sourceComponent = built; else setSource(card.modelData.file, { app: h.app }) } }
            }
        }
    }

    component Empty: T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; bottomPadding: 6 }
    // A line with a title, something under it, and something on the right.
    component Entry: Press {
        id: en
        property string under
        property string side
        property bool first: false
        width: parent ? parent.width : 0; height: under ? 52 : 40; radius: 7; ringInside: true
        Rectangle { visible: !en.first; width: parent.width; height: 1; color: Theme.fill2 }
        Rectangle { anchors { fill: parent; leftMargin: -8; rightMargin: -8; topMargin: 1 } radius: 7; color: en.hovered ? Theme.fill2 : "transparent" }
        Column {
            spacing: 1; anchors { left: parent.left; right: sideT.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            T { text: en.label; width: parent.width; elide: Text.ElideRight; font.weight: Font.Medium }
            T { visible: text; text: en.under; quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight }
        }
        T { id: sideT; text: en.side; quiet: true; font.pixelSize: 13; anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
    }

    Component {
        id: todo
        Column {
            id: tc
            property bool every: false
            readonly property string side: HubData.todo.length > 3 ? HubData.todo.length + " things" : ""
            Empty { visible: !HubData.todo.length; text: "Nothing. Everything is in order." }
            Repeater { model: tc.every ? HubData.todo : HubData.todo.slice(0, 3); Entry { required property var modelData; required property int index; first: index === 0; label: modelData.text; under: modelData.why ?? ""; side: "Fix"; onClicked: h.app.open(modelData) } }
            Btn { visible: HubData.todo.length > 3; label: tc.every ? "Show fewer" : "Show all " + HubData.todo.length; onClicked: tc.every = !tc.every }
        }
    }
    Component { id: views; HubViews { days: Words.week(HubData.daily, HubData.now); readonly property string side: Words.weekSide(days) } }
    Component {
        id: watch
        Column {
            readonly property var rows: Words.watched(HubData.watched, HubData.series, HubData.episodes).slice(0, 4)
            readonly property real most: Math.max(1, ...rows.map(r => r.viewers))
            readonly property string side: HubData.totals.watched_this_week + " of " + Words.many(HubData.totals.accounts, "account") + " watched this week"
            spacing: 12; bottomPadding: 6
            Empty { visible: !parent.rows.length; text: "Nobody has watched anything yet." }
            Repeater {
                model: parent.rows
                Column {
                    required property var modelData
                    width: parent.width; spacing: 6
                    Item { width: parent.width; height: 18
                        T { text: modelData.name; width: parent.width - 90; elide: Text.ElideRight; font.weight: Font.Medium }
                        T { text: Words.many(modelData.viewers, "viewer"); quiet: true; font.pixelSize: 13; anchors.right: parent.right } }
                    Rectangle { width: parent.width; height: 6; radius: 3; color: Theme.fill2; Rectangle { width: Math.max(6, parent.width * modelData.viewers / parent.parent.parent.most); height: 6; radius: 3; color: Theme.main } }
                }
            }
        }
    }
    Component {
        id: coming
        Column {
            Empty { visible: !HubData.coming.length; text: "No lives or premieres are planned." }
            Repeater { model: HubData.coming.slice(0, 4); Entry { required property var modelData; required property int index; first: index === 0; label: modelData.name; under: modelData.kind + (modelData.draft ? ", hidden" : ""); side: modelData.on ? "On now" : modelData.at ? Words.when(modelData.at, HubData.now, Shell.clock24) : "No time yet"; onClicked: { h.app.go("live"); if (modelData.kind === "Live") h.app.edit("stream", modelData.row) } } }
            Btn { visible: !HubData.coming.length; label: "Plan a live"; icon: "plus"; onClicked: { h.app.go("live"); h.app.edit("stream") } }
        }
    }
    Component {
        id: titles
        Column {
            id: tl
            readonly property real c1: width * .44
            readonly property real c2: width * .62
            readonly property var rows: HubData.series.slice(0, 6)
            Empty { visible: !tl.rows.length; text: "No shows yet." }
            Item { visible: tl.rows.length > 0; width: parent.width; height: 28; T { text: "Title"; quiet: true } T { text: "Type"; quiet: true; x: tl.c1 } T { text: "Status"; quiet: true; x: tl.c2 } T { text: "Episodes"; quiet: true; anchors.right: parent.right } }
            Repeater {
                model: tl.rows
                Press {
                    id: r
                    required property var modelData
                    readonly property var state_: Words.status(modelData, HubData.episodes, HubData.now, Shell.clock24)
                    width: tl.width; height: 54; label: modelData.name; ringInside: true; onClicked: { h.app.chosen = modelData.id; h.app.go("shows") }
                    Rectangle { width: parent.width; height: 1; color: Theme.fill2 }
                    Rectangle { anchors { fill: parent; leftMargin: -8; rightMargin: -8; topMargin: 1 } radius: 7; color: r.hovered ? Theme.fill2 : "transparent" }
                    HubStill { width: 60; height: 34; source: HubData.picture(r.modelData.card_wide_url || r.modelData.backdrop_url || Words.episodesOf(HubData.episodes, r.modelData.id)[0]?.thumbnail_url || r.modelData.cover_url); anchors.verticalCenter: parent.verticalCenter }
                    T { x: 73; width: tl.c1 - 85; text: r.modelData.name; font.pixelSize: 15; font.weight: Font.Medium; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                    T { x: tl.c1; text: Words.word(r.modelData); anchors.verticalCenter: parent.verticalCenter }
                    HubDot { x: tl.c2; width: tl.width - x - 70; tone: r.state_.tone; text: r.state_.text; anchors.verticalCenter: parent.verticalCenter }
                    T { text: Words.episodesOf(HubData.episodes, r.modelData.id).length; anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
                }
            }
        }
    }
    Component {
        id: uploads
        Column {
            spacing: 10
            Empty { visible: !HubData.uploads.length; text: "Nothing is uploading." }
            Repeater { model: HubData.uploads.slice(-3); HubUpload { required property var modelData; up: modelData; width: parent.width; plain: true } }
            Btn { visible: !HubData.uploads.length; label: "New upload"; icon: "upload"; onClicked: h.app.edit("upload") }
        }
    }
    Component {
        id: live
        Column {
            spacing: 10
            HubDot { width: parent.width; size: 15; tone: HubData.onAir.length ? "live" : "off"; text: HubData.onAir.length ? HubData.onAir[0].name + " is on air" : "Off air" }
            Btn { label: HubData.onAir.length ? "Manage" : "Go live"; icon: "live"; onClicked: h.app.go("live") }
        }
    }
    Component {
        id: scripts
        Column {
            Empty { visible: !HubData.scripts.length; text: "No scripts yet." }
            Repeater { model: HubData.scripts.slice(0, 4); Entry { required property var modelData; required property int index; first: index === 0; label: modelData.title; under: modelData.project; side: Words.dateText(modelData.created_at, HubData.now); onClicked: h.app.go("scripts") } }
        }
    }
    Component {
        id: places
        Column {
            Empty { visible: !HubData.places.length; text: "No locations yet." }
            Repeater { model: HubData.places.slice(0, 4); Entry { required property var modelData; required property int index; first: index === 0; label: modelData.name; under: modelData.address; side: modelData.location_type; onClicked: { h.app.go("places"); h.app.place = modelData.id } } }
        }
    }
    Component {
        id: log
        Column {
            Empty { visible: !HubData.log.length; text: "No changes yet." }
            Repeater { model: HubData.log.slice(0, 5); Item { required property var modelData; width: parent.width; height: 32
                T { text: Words.change(modelData); width: parent.width - 120; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                T { text: Words.ago(modelData.at, HubData.now); quiet: true; font.pixelSize: 13; anchors { right: parent.right; verticalCenter: parent.verticalCenter } } } }
        }
    }
}
