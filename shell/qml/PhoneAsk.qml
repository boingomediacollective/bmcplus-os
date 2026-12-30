import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import BMC.System
import "catalog.js" as Catalog
// "A phone wants to send you something." It stays until somebody answers, or the phone gives up.
Window {
    id: w
    readonly property var ask: Phones.question
    readonly property bool on: ask.id !== undefined
    property var last: ({})
    onAskChanged: if (ask.id !== undefined) last = ask      // `on` may not have followed yet
    onOnChanged: if (on && Shell.inside) Audio.play("notify")
    visible: on && Shell.inside; color: "transparent"; title: "Files from a phone"
    width: 400; height: words.implicitHeight + 104
    LayerShell.Window.scope: "dock"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop
    LayerShell.Window.margins.top: 14
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityOnDemand
    Glass {
        anchors { fill: parent; margins: 2 } radius: 18; tint: Theme.panel; live: true
        Accessible.role: Accessible.AlertMessage; Accessible.name: head.text + ". " + list.text
        Rectangle { x: 22; y: 22; width: 46; height: 46; radius: 23; color: Theme.on; Glyph { name: "phone"; size: 24; color: Theme.pickInk; anchors.centerIn: parent } }
        Column { id: words; x: 84; y: 20; width: parent.width - 106; spacing: 3
            T { id: head; text: (w.last.who ?? "") + " wants to send " + (w.last.count === 1 ? "a file" : (w.last.count ?? 0) + " files"); font.pixelSize: 17; font.weight: Font.DemiBold; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight }
            T { id: list; width: parent.width; quiet: true; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                text: { const n = w.last.names ?? [], more = (w.last.count ?? 0) - n.length; return n.join(", ") + (more > 0 ? " and " + more + " more" : "") + " (" + Catalog.size(w.last.size ?? 0) + ")" } } }
        Row { spacing: 8; anchors { right: parent.right; bottom: parent.bottom; margins: 20 }
            Btn { big: true; label: "Decline"; onClicked: Phones.answer(w.last.id, false) }
            Btn { big: true; main: true; label: "Accept"; onClicked: Phones.answer(w.last.id, true) } }
    }
}
