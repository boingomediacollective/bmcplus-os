import QtQuick
import BMC.System
// Notes: write something down, find it again. Every note saves itself.
FocusScope {
    id: a
    property string id
    property string saved
    property string problem
    property bool loading: false
    readonly property string title: "Notes"
    property var pinned: Desk.load("notesPinned", [])
    onPinnedChanged: Desk.save("notesPinned", pinned)
    focus: true
    NoteBook { id: book }
    readonly property var shown: {
        const t = find.text.trim().toLowerCase()
        const l = book.notes.filter(n => !t || n.text.toLowerCase().includes(t))
        return l.filter(n => pinned.includes(n.id)).concat(l.filter(n => !pinned.includes(n.id)))
    }
    function keep() {
        wait.stop()
        if (!id || ed.text === saved) return true
        problem = book.keep(id, ed.text)
        if (!problem) saved = ed.text
        return !problem
    }
    // The file gets the name of its first line once you are done with it.
    function leave() {
        if (!id) return true
        if (!keep()) return false
        if (ed.text.trim() === "") { const gone = id; id = ""; Files.moveToTrash(book.path(gone)); return true }
        const now = book.settle(id)
        if (now !== id && pinned.includes(id)) pinned = pinned.map(p => p === id ? now : p)
        id = now
        return true
    }
    function open(n) { if (n === id) { ed.forceActiveFocus(); return } const want = n; if (!leave()) return; loading = true; id = want; saved = book.read(want); ed.text = saved; loading = false; problem = ""; ed.cursorPosition = ed.length; ed.forceActiveFocus() }
    function fresh() { if (id && ed.text.trim() === "") { ed.forceActiveFocus(); return } if (!leave()) return; id = ""; const n = book.create(); if (n) { find.text = ""; open(n) } else problem = "A new note couldn’t be made. Is there room left?" }
    function drop(n) {
        if (n === id) { keep(); id = ""; loading = true; ed.text = ""; saved = ""; loading = false }
        if (Files.moveToTrash(book.path(n))) { Audio.play("trash"); pinned = pinned.filter(p => p !== n) } else problem = "It couldn’t be moved to the trash."
    }
    // On an empty line the box goes in front, otherwise the line gets ticked, unticked or a box.
    function box() {
        const s = ed.text.lastIndexOf("\n", ed.cursorPosition - 1) + 1, c = ed.text.charAt(s), at = ed.cursorPosition
        if (c === "☐" || c === "☑") { ed.remove(s, Math.min(ed.length, s + 2)); ed.cursorPosition = Math.max(s, at - 2) } else { ed.insert(s, "☐ "); ed.cursorPosition = at + 2 }
        ed.forceActiveFocus()
    }
    function when(d) { const n = new Date(), days = Math.round((new Date(n.getFullYear(), n.getMonth(), n.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 864e5); return days <= 0 ? Qt.formatTime(d, Shell.clock24 ? "HH:mm" : "h:mm AP") : days === 1 ? "Yesterday" : days < 7 ? Qt.formatDate(d, "dddd") : Qt.formatDate(d, d.getFullYear() === n.getFullYear() ? "MMM d" : "MMM d, yyyy") }
    function keepOpen() { return !leave() }
    Component.onCompleted: if (shown.length) open(shown[0].id)
    Component.onDestruction: keep()
    Timer { id: wait; interval: 700; onTriggered: a.keep() }
    Shortcut { sequence: "Ctrl+N"; onActivated: a.fresh() }
    Shortcut { sequence: "Ctrl+F"; onActivated: find.forceActiveFocus() }
    Shortcut { sequence: "Ctrl+S"; onActivated: a.keep() }
    Shortcut { sequence: "Ctrl+L"; onActivated: a.box() }
    Pop { id: menu }

    SidePane {
        id: side
        width: Math.max(210, Math.min(270, a.width * .34))
        SearchBox { id: find; width: parent.width - 42; hint: "Search notes" }
        IconBtn { icon: "plus"; label: "New note"; size: 34; anchors.right: parent.right; onClicked: a.fresh() }
        ListView {
            id: list
            anchors { fill: parent; topMargin: 44 } clip: true; spacing: 2; boundsBehavior: Flickable.StopAtBounds
            model: a.shown
            delegate: Press {
                id: r
                required property var modelData
                readonly property bool on: a.id === modelData.id
                width: ListView.view.width; height: 62; ringInside: true; label: modelData.title || "New note"
                Accessible.role: Accessible.ListItem; Accessible.selected: on
                onClicked: a.open(modelData.id)
                Rectangle { anchors.fill: parent; radius: 8; color: r.on ? Theme.on : r.hovered ? Theme.fill2 : "transparent" }
                Glyph { visible: a.pinned.includes(r.modelData.id); name: "pin"; size: 13; color: r.on ? Theme.pickInk : Theme.quiet; anchors { right: parent.right; rightMargin: 10; top: parent.top; topMargin: 12 } }
                Column {
                    x: 12; width: parent.width - 34; spacing: 3; anchors.verticalCenter: parent.verticalCenter
                    T { text: r.label; width: parent.width; elide: Text.ElideRight; font.weight: Font.DemiBold; color: r.on ? Theme.pickInk : Theme.ink }
                    T { text: a.when(r.modelData.when) + (r.modelData.line ? "   " + r.modelData.line : ""); width: parent.width; elide: Text.ElideRight; font.pixelSize: 13; color: r.on ? Theme.pickInk : Theme.quiet }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: { const n = r.modelData.id, p = a.pinned.includes(n); menu.show([{ name: p ? "Unpin" : "Keep at the top", icon: "pin", go: () => a.pinned = Shell.flip(a.pinned, n) }, { name: "Show in Files", icon: "files", go: () => { a.keep(); Shell.reveal(book.path(n)) } }, { line: true }, { name: "Move to trash", icon: "trash", go: () => a.drop(n) }]) }
                }
            }
        }
        T { visible: list.count === 0; text: find.text ? "No note says that." : "No notes yet."; quiet: true; anchors.centerIn: parent }
    }

    Item {
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom }
        Row {
            visible: a.id !== ""; x: 14; y: 10; spacing: 4
            IconBtn { icon: "tick"; label: "Checklist line (Ctrl+L)"; onClicked: a.box() }
            IconBtn { icon: "pin"; label: a.pinned.includes(a.id) ? "Unpin" : "Keep at the top"; on: a.pinned.includes(a.id); onClicked: a.pinned = Shell.flip(a.pinned, a.id) }
        }
        T { visible: a.id !== "" && a.width > 560; y: 18; anchors.horizontalCenter: parent.horizontalCenter; text: a.problem || (ed.text === a.saved ? "Saved" : ""); quiet: !a.problem; color: a.problem ? Theme.error : Theme.quiet; font.pixelSize: 13 }
        IconBtn { visible: a.id !== ""; icon: "trash"; label: "Move to trash"; y: 10; anchors { right: parent.right; rightMargin: 14 } onClicked: a.drop(a.id) }
        Flickable {
            id: fl
            visible: a.id !== ""
            anchors { fill: parent; topMargin: 50 } clip: true; contentWidth: width; contentHeight: Math.max(height, ed.implicitHeight); boundsBehavior: Flickable.StopAtBounds
            function follow(r) { if (contentY > r.y - 20) contentY = Math.max(0, r.y - 20); else if (contentY + height < r.y + r.height + 20) contentY = r.y + r.height + 20 - height }
            TextEdit {
                id: ed
                width: fl.width; height: Math.max(implicitHeight, fl.height); leftPadding: 24; rightPadding: 24; topPadding: 10; bottomPadding: 30; wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText
                color: Theme.ink; font.family: "Geist"; font.pixelSize: 16; selectByMouse: true; selectionColor: "#2168eb"; selectedTextColor: "white"; persistentSelection: true
                Accessible.name: "Note"
                onTextChanged: if (!a.loading) wait.restart()
                onCursorRectangleChanged: fl.follow(cursorRectangle)
                Keys.onReturnPressed: e => {   // a checklist goes on by itself, and ends on an empty line
                    const s = text.lastIndexOf("\n", cursorPosition - 1) + 1, line = text.slice(s, cursorPosition)
                    if (!/^[☐☑] /.test(line)) { e.accepted = false; return }
                    if (line.trim().length < 2) remove(s, cursorPosition)
                    else insert(cursorPosition, "\n☐ ")
                }
                TapHandler {
                    onTapped: p => {
                        const at = ed.positionAt(p.position.x, p.position.y)
                        for (const i of [at, at - 1]) {
                            const c = ed.text.charAt(i), b = ed.positionToRectangle(i), e = ed.positionToRectangle(i + 1)
                            if ((c === "☐" || c === "☑") && p.position.x >= b.x - 4 && p.position.x <= e.x + 4) { ed.remove(i, i + 1); ed.insert(i, c === "☐" ? "☑" : "☐"); return }
                        }
                    }
                }
            }
        }
        Column {
            visible: a.id === ""; anchors.centerIn: parent; spacing: 12
            AppIcon { app: "notes"; size: 84; anchors.horizontalCenter: parent.horizontalCenter }
            T { text: "Write something down"; font.pixelSize: 20; font.weight: Font.DemiBold; anchors.horizontalCenter: parent.horizontalCenter }
            Btn { label: "New note"; icon: "plus"; main: true; anchors.horizontalCenter: parent.horizontalCenter; onClicked: a.fresh() }
            T { visible: a.problem !== ""; text: a.problem; color: Theme.error }
        }
    }
}
