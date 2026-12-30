import QtQuick
// A field for finding things in a list.
FocusScope {
    id: s
    property alias text: input.text
    property string hint: "Search"
    signal accepted()
    signal edited(string text)
    implicitWidth: 210; implicitHeight: 34
    Rectangle { anchors.fill: parent; radius: 8; color: Theme.inputFill; border.width: input.activeFocus ? 2 : 1; border.color: input.activeFocus ? Theme.focus : Theme.ring }
    Glyph { name: "search"; size: 15; x: 10; color: Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
    TextInput {
        id: input
        anchors { fill: parent; leftMargin: 33; rightMargin: clear.visible ? 32 : 10 }
        focus: true; activeFocusOnTab: true; clip: true; selectByMouse: true; verticalAlignment: TextInput.AlignVCenter; maximumLength: 200
        color: Theme.ink; font.family: "Geist"; font.pixelSize: 14; selectionColor: "#2168eb"; selectedTextColor: "white"
        Accessible.role: Accessible.EditableText; Accessible.name: s.hint
        Keys.onEscapePressed: e => { if (text) text = ""; else e.accepted = false }
        onTextChanged: s.edited(text)
        onAccepted: s.accepted()
        T { visible: !input.text; text: s.hint; quiet: true; width: parent.width; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
    }
    Press { id: clear; visible: input.text !== ""; width: 24; height: 24; label: "Clear"; anchors { right: parent.right; rightMargin: 5; verticalCenter: parent.verticalCenter } onClicked: { input.text = ""; input.forceActiveFocus() } Glyph { name: "close"; size: 12; color: Theme.quiet; anchors.centerIn: parent } }
}
