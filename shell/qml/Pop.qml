import QtQuick
import QtQuick.Controls.Basic
import BMC.System
// The right-click menu, the same everywhere. It is a window of its own, so it can reach past the edge of
// the one it belongs to. show([{ name, icon, side, on, off, go } or { line: true }])
Menu {
    id: m
    popupType: Popup.Window
    property var rows: []
    property bool whole: false      // its window covers the screen, so stay inside it; the window manager minds the rest
    function show(list, at) {       // at: where its corner goes, or the pointer. A dock says { above: y } or { beside: x }
        rows = list.filter(r => r)
        if (at?.above !== undefined) popup(at.x - implicitWidth / 2, at.above - implicitHeight)
        else if (at?.beside !== undefined) popup(at.beside, at.y - implicitHeight / 2)
        else if (at && whole) popup(Math.max(4, Math.min(at.x, parent.width - implicitWidth - 6)), Math.max(4, Math.min(at.y, parent.height - implicitHeight - 6)))
        else if (at) popup(at.x, at.y)
        else popup()
    }
    padding: 6; implicitWidth: 236; implicitHeight: rows.reduce((n, r) => n + (r.line ? 9 : 34), 12)
    background: Rectangle { radius: 11; color: Theme.solid; border.color: Theme.ring }
    font.family: "Geist"; font.pixelSize: 14
    Instantiator {
        model: m.rows
        onObjectAdded: (i, o) => m.insertItem(i, o)
        onObjectRemoved: (i, o) => m.removeItem(o)
        delegate: MenuItem {
            id: it
            required property var modelData
            readonly property bool line: modelData.line === true
            text: modelData.name ?? ""; enabled: !line && !modelData.off
            implicitHeight: line ? 9 : 34; implicitWidth: 224; padding: 0
            Accessible.name: text
            onTriggered: { const go = modelData.go; if (go) Qt.callLater(go) }
            background: Item {
                Rectangle { visible: it.line; width: parent.width - 16; height: 1; color: Theme.fill2; anchors.centerIn: parent }
                Rectangle { visible: !it.line && it.highlighted; anchors.fill: parent; radius: 7; color: Theme.fill2 }
            }
            contentItem: Item {
                visible: !it.line; opacity: it.enabled ? 1 : .45
                Glyph { visible: name !== ""; name: it.modelData.on ? "check" : it.modelData.icon ?? ""; size: 16; x: 10; anchors.verticalCenter: parent.verticalCenter }
                T { text: it.text; x: 38; width: parent.width - 38 - side.width - 18; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                T { id: side; text: it.modelData.side ?? ""; quiet: true; font.pixelSize: 13; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } }
            }
            indicator: null; arrow: null
        }
    }
}
