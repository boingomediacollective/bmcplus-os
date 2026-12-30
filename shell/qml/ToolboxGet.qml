import QtQuick
import BMC.System
import "catalog.js" as Catalog
Column {
    id: g
    property var box
    readonly property int cols: width > 620 ? 2 : 1
    readonly property bool looking: Toolbox.search !== ""
    readonly property var near: Catalog.matches(Toolbox.search)
    component Head: T { topPadding: 22; bottomPadding: 4; font.pixelSize: 16; font.weight: Font.DemiBold; font.letterSpacing: -.1 }
    component Rows: Grid {
        id: rows
        property var apps: []
        width: g.width; columns: g.cols; columnSpacing: 32
        Repeater {
            model: rows.apps
            Item {
                required property var modelData
                required property int index
                width: (rows.width - 32 * (g.cols - 1)) / g.cols; height: row.height
                Rectangle { visible: parent.index >= g.cols; width: parent.width; height: 1; color: Theme.fill2 }
                ToolboxRow { id: row; app: parent.modelData; width: parent.width; onOffer: at => g.box.offer(openId, row, at) }
            }
        }
    }

    Item {
        width: parent.width; height: 36
        T { text: "Get apps"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; anchors.verticalCenter: parent.verticalCenter }
        SearchBox { width: Math.min(280, parent.width - 140); focus: true; anchors { right: parent.right; verticalCenter: parent.verticalCenter } hint: "Search every app"; onEdited: t => Toolbox.search = t }
    }
    T { visible: !Toolbox.ready; topPadding: 14; width: parent.width; wrapMode: Text.WordWrap; quiet: true; text: "This version of bmcOS can’t install apps." }

    // Looking for something
    Column {
        visible: g.looking && Toolbox.ready; width: parent.width
        Head { visible: g.near.length > 0; text: "Picked for you" }
        Rows { apps: g.looking ? g.near : [] }
        Head { text: "From Flathub"; }
        T { bottomPadding: 6; width: parent.width; wrapMode: Text.WordWrap; quiet: true; font.pixelSize: 13; text: "The app store most Linux systems use. Check who made an app before you install it." }
        T {
            visible: text !== ""; topPadding: 8; width: parent.width; wrapMode: Text.WordWrap; quiet: true
            text: Toolbox.searching ? "Searching…" : Toolbox.offline ? "Can’t reach Flathub. Check the Wi-Fi, then search again." : Toolbox.search.length < 2 ? "Type one more letter." : rest.apps.length === 0 ? "Nothing else matches “" + Toolbox.search + "”." : ""
        }
        Rows {
            id: rest
            apps: g.looking ? Toolbox.found.filter(a => !g.near.some(n => n.id === a.id)).map(a => ({ id: a.id, name: a.name, icon: a.icon, about: (a.official ? "From its maker. " : "") + a.about })) : []
        }
    }

    // Everything worth offering
    Column {
        visible: !g.looking && Toolbox.ready; width: parent.width
        Repeater {
            model: Catalog.groups
            Column { required property var modelData; width: g.width; Head { text: parent.modelData.name } Rows { apps: parent.modelData.apps } }
        }
        ToolboxWindows { width: parent.width }
        Item { width: 1; height: 18 }
        Line {
            title: "Gaming"; info: Shell.gaming ? "It has its own page on the left." : "Checks what this laptop can play, and adds Steam and other launchers."
            Switch { label: "Gaming"; on: Shell.gaming; onFlipped: v => { Shell.gaming = v; if (v) g.box.go("games") } }
        }
    }
}
