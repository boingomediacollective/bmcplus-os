import QtQuick
import BMC.System
// Plain text: notes, scripts and lists.
FocusScope {
    id: t
    property string path
    property bool touched: false
    property string problem
    property bool leaving: false
    readonly property string title: (path ? path.split("/").pop() : "Untitled") + (touched ? " (not saved)" : "")
    signal done()
    focus: true
    function show(file) {
        const r = Files.readText(file)
        if (r.problem) { problem = r.problem; return }
        path = file; ed.text = r.text; touched = false; problem = ""; ed.cursorPosition = 0; ed.forceActiveFocus()
    }
    function save() {
        if (!path) { naming.visible = true; nm.text = "Untitled.txt"; nm.input.forceActiveFocus(); nm.input.select(0, 8); return false }
        problem = Files.saveText(path, ed.text)
        if (!problem) touched = false
        return !problem
    }
    function keepOpen() { if (!touched) return false; ask.shown = true; return true }
    Component.onCompleted: ed.forceActiveFocus()
    Shortcut { sequence: "Ctrl+S"; onActivated: t.save() }
    Shortcut { sequence: "Ctrl+N"; onActivated: Shell.openApps.append({ appId: "text", file: "", key: ++Shell.made }) }
    Row {
        x: 12; y: 9; spacing: 8
        Btn { label: "Save"; icon: "save"; enabled: t.touched || !t.path; onClicked: { t.save(); if (t.path) ed.forceActiveFocus() } }
        T { text: t.problem || (t.path ? t.path.replace(Desk.home, "Home").split("/").slice(0, -1).join(" / ") : "Not saved yet"); color: t.problem ? Theme.error : Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
    }
    Row {
        anchors { right: parent.right; rightMargin: 12 } y: 9; spacing: 4
        Btn { label: "A−"; onClicked: ed.font.pixelSize = Math.max(11, ed.font.pixelSize - 1) }
        Btn { label: "A+"; onClicked: ed.font.pixelSize = Math.min(32, ed.font.pixelSize + 1) }
    }
    Rectangle { y: 50; width: parent.width; height: 1; color: Theme.fill2 }
    Flickable {
        id: fl
        anchors { fill: parent; topMargin: 51 } clip: true; contentWidth: width; contentHeight: Math.max(height, ed.implicitHeight); boundsBehavior: Flickable.StopAtBounds
        function follow(r) { if (contentY > r.y - 20) contentY = Math.max(0, r.y - 20); else if (contentY + height < r.y + r.height + 20) contentY = r.y + r.height + 20 - height }
        TextEdit {
            id: ed
            width: fl.width; height: Math.max(implicitHeight, fl.height); padding: 22; wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText
            color: Theme.ink; font.family: "Geist"; font.pixelSize: 15; selectByMouse: true; selectionColor: "#2168eb"; selectedTextColor: "white"; persistentSelection: true
            Accessible.name: "Text"
            onTextChanged: t.touched = true
            onCursorRectangleChanged: fl.follow(cursorRectangle)
            Component.onCompleted: t.touched = false
        }
    }
    Rectangle {
        id: naming
        visible: false; anchors.fill: parent; color: Qt.rgba(0, 0, 0, .5)
        Keys.onEscapePressed: { visible = false; ed.forceActiveFocus() }
        MouseArea { anchors.fill: parent; hoverEnabled: true }
        Glass {
            tint: Theme.solid; radius: 16; width: 380; height: 176; anchors.centerIn: parent
            T { x: 22; y: 20; text: "Save in Documents"; font.pixelSize: 18; font.weight: Font.DemiBold }
            Field { id: nm; label: "File name"; x: 22; y: 58; width: parent.width - 44; height: 44; onAccepted: yes.clicked() }
            Row { spacing: 8; anchors { right: parent.right; bottom: parent.bottom; margins: 20 }
                Btn { label: "Cancel"; onClicked: { naming.visible = false; t.leaving = false; ed.forceActiveFocus() } }
                Btn { id: yes; label: "Save"; main: true; enabled: nm.text.trim() !== ""; onClicked: {
                    const n = nm.text.trim()
                    t.path = Files.freshPath(Desk.home + "/Documents", n.includes(".") ? n : n + ".txt")
                    if (t.save()) { naming.visible = false; ed.forceActiveFocus(); if (t.leaving) t.done() } else { t.path = ""; naming.visible = false } } }
            }
        }
    }
    Rectangle {
        id: ask
        property bool shown: false
        visible: shown; anchors.fill: parent; color: Qt.rgba(0, 0, 0, .5)
        onShownChanged: if (shown) sv.forceActiveFocus()
        Keys.onEscapePressed: { shown = false; ed.forceActiveFocus() }
        MouseArea { anchors.fill: parent; hoverEnabled: true }
        Glass {
            tint: Theme.solid; radius: 16; width: 380; height: 140; anchors.centerIn: parent
            T { x: 22; y: 22; text: "Save your changes first?"; font.pixelSize: 18; font.weight: Font.DemiBold }
            Row { spacing: 8; anchors { right: parent.right; bottom: parent.bottom; margins: 20 }
                Btn { label: "Don’t save"; onClicked: { t.touched = false; t.done() } }
                Btn { label: "Cancel"; onClicked: { ask.shown = false; ed.forceActiveFocus() } }
                Btn { id: sv; label: "Save"; main: true; onClicked: { ask.shown = false; t.leaving = true; if (t.save()) t.done() } }
            }
        }
    }
}
