import QtQuick
import BMC.System
import "catalog.js" as Catalog
// What this laptop can play. Every answer says why, and only games that fit get a button.
Column {
    id: g
    property var box
    readonly property bool looking: Games.search !== ""
    readonly property var steam: Programs.installed.find(a => a.flatpak === "com.valvesoftware.Steam" && a.main) ?? null
    readonly property var rank: ({ well: 0, low: 1, unsure: 2, checking: 3, offline: 4, no: 5 })
    readonly property var shown: {
        const list = looking ? Games.found : Catalog.games
        return looking ? list : list.slice().sort((a, b) => rankOf(a.id) - rankOf(b.id))
    }
    function rankOf(id) { return rank[Games.answers[id]?.state] ?? 3 }
    Component.onDestruction: Games.search = ""

    T { text: "Gaming"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; height: 36; verticalAlignment: Text.AlignVCenter }
    Item { width: 1; height: 14 }
    Rectangle {
        width: parent.width; height: about.implicitHeight + 36; radius: 12; color: Theme.fill
        Column {
            id: about
            x: 20; y: 18; width: parent.width - 40; spacing: 5
            T {
                width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 18; font.weight: Font.DemiBold; font.letterSpacing: -.3
                text: Games.strength <= 0 ? "bmcOS can’t tell what this laptop can play" : Games.strength < 2 ? "Small and older games fit this laptop" : Games.strength < 7 ? "Older and lighter games fit this laptop" : Games.strength < 20 ? "Most games fit, on low to medium settings" : "Nearly every game fits this laptop"
            }
            T { width: parent.width; wrapMode: Text.WordWrap; quiet: true; text: Sys.hardware.graphics + ", " + Sys.hardware.memory + " GB of memory" + (Games.strength > 0 && Games.strength < 2 ? ". Big new games won’t run here." : ".") }
        }
    }

    T { topPadding: 22; bottomPadding: 4; text: "Game launchers"; font.pixelSize: 16; font.weight: Font.DemiBold }
    Repeater {
        model: Catalog.launchers
        Item {
            required property var modelData
            required property int index
            width: g.width; height: row.height
            Rectangle { visible: parent.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
            ToolboxRow { id: row; app: parent.modelData; width: parent.width; onOffer: at => g.box.offer(openId, row, at) }
        }
    }

    Item {
        width: parent.width; height: 66
        T { text: g.looking ? "On Steam" : "Will it run?"; font.pixelSize: 16; font.weight: Font.DemiBold; anchors { bottom: parent.bottom; bottomMargin: 14 } }
        SearchBox { width: Math.min(280, parent.width - 120); anchors { right: parent.right; bottom: parent.bottom; bottomMargin: 6 } hint: "Check any Steam game"; onEdited: t => Games.search = t }
    }
    T {
        visible: text !== ""; topPadding: 4; bottomPadding: 6; quiet: true; width: parent.width; wrapMode: Text.WordWrap
        text: !g.looking ? (g.steam ? "" : "Get Steam above to play these.") : Games.searching ? "Searching…" : Games.offline ? "Can’t reach Steam. Check your Wi-Fi, then search again." : Games.search.length < 2 ? "Type one more letter." : g.shown.length === 0 ? "Steam has no game called “" + Games.search + "”. Games from other places can’t be checked yet." : ""
    }
    Repeater {
        model: g.shown
        Item {
            id: r
            required property var modelData
            required property int index
            readonly property var answer: Games.answers[modelData.id] ?? ({ state: "checking", why: "" })
            readonly property bool fits: answer.state === "well" || answer.state === "low"
            width: g.width; height: Math.max(60, words.implicitHeight + 20)
            Component.onCompleted: Games.check(modelData.id)
            Rectangle { visible: r.index > 0; width: parent.width; height: 1; color: Theme.fill2 }
            Column {
                id: words
                anchors { left: parent.left; right: side.left; rightMargin: 16; verticalCenter: parent.verticalCenter } spacing: 2
                T { text: r.modelData.name; font.pixelSize: 15; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
                T { visible: text !== ""; text: r.answer.why; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap }
            }
            Row {
                id: side
                anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 14
                Row {
                    spacing: 7; anchors.verticalCenter: parent.verticalCenter
                    Glyph { visible: name !== ""; name: ({ well: "check", low: "check", no: "close" })[r.answer.state] ?? ""; size: 15; color: words2.color; anchors.verticalCenter: parent.verticalCenter }
                    T { id: words2; font.weight: Font.Medium; quiet: r.answer.state !== "well"; text: ({ well: "Should run well", low: "Low settings", no: "Won’t run here", unsure: "Not sure", checking: "Checking…", offline: "Can’t check now" })[r.answer.state] ?? "" }
                }
                Btn {
                    visible: r.answer.state === "offline" || (g.steam !== null && (r.fits || r.answer.state === "unsure"))
                    width: 104; height: 32; anchors.verticalCenter: parent.verticalCenter
                    label: r.answer.state === "offline" ? "Try again" : "See on Steam"
                    Accessible.name: label + ", " + r.modelData.name
                    onClicked: r.answer.state === "offline" ? Games.check(r.modelData.id) : Programs.start(g.steam.id, ["steam://store/" + r.modelData.id])
                }
            }
        }
    }
    T { topPadding: 14; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap; text: "These are estimates. bmcOS compares this laptop’s graphics and memory with what each maker asks for on Steam, and looks up on ProtonDB if players got it working without Windows. Games that come as an EXE from outside Steam aren’t checked." }
}
