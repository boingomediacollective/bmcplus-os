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
                width: (rows.width - 32 * (g.cols - 1)) / g.cols; height: 62
                Rectangle { visible: parent.index >= g.cols; width: parent.width; height: 1; color: Theme.fill2 }
                ToolboxRow { app: parent.modelData; width: parent.width }
            }
        }
    }

    Item {
        width: parent.width; height: 36
        T { text: "Get apps"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; anchors.verticalCenter: parent.verticalCenter }
        FocusScope {
            width: Math.min(280, parent.width - 140); height: 34; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            Rectangle { anchors.fill: parent; radius: 8; color: Theme.inputFill; border.width: find.activeFocus ? 2 : 1; border.color: find.activeFocus ? Theme.focus : Theme.ring }
            Glyph { x: 11; name: "search"; size: 16; color: Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
            TextInput {
                id: find
                anchors { fill: parent; leftMargin: 36; rightMargin: 34 } verticalAlignment: TextInput.AlignVCenter; clip: true; focus: true; activeFocusOnTab: true
                color: Theme.ink; font.family: "Geist"; font.pixelSize: 14; selectByMouse: true; selectionColor: "#2168eb"; selectedTextColor: "white"; maximumLength: 80
                Accessible.name: "Search every app"
                onTextChanged: Toolbox.search = text
                Keys.onEscapePressed: text = ""
                T { visible: !find.text; text: "Search every app"; quiet: true; anchors.verticalCenter: parent.verticalCenter }
            }
            Press { visible: find.text !== ""; width: 26; height: 26; label: "Clear the search"; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter } onClicked: { find.text = ""; find.forceActiveFocus() } Glyph { name: "close"; size: 14; anchors.centerIn: parent } }
        }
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
            model: Catalog.groups.filter(x => !x.extra)
            Column { required property var modelData; width: g.width; Head { text: parent.modelData.name } Rows { apps: parent.modelData.apps } }
        }
        ToolboxWindows { width: parent.width }
        Item { width: 1; height: 18 }
        Line {
            title: "Gaming"; info: "Steam and other game launchers. Leave this off to keep them out of the way."
            Switch { label: "Gaming"; on: Shell.gaming; onFlipped: v => Shell.gaming = v }
        }
        Rows { visible: Shell.gaming; apps: Shell.gaming ? Catalog.groups.find(x => x.extra).apps : [] }
    }
}
