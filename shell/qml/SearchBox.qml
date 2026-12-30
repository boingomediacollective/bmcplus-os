import QtQuick
// A field for finding things in a list.
FocusScope {
    id: s
    property string hint
    signal edited(string text)
    height: 34
    Rectangle { anchors.fill: parent; radius: 8; color: Theme.inputFill; border.width: find.activeFocus ? 2 : 1; border.color: find.activeFocus ? Theme.focus : Theme.ring }
    Glyph { x: 11; name: "search"; size: 16; color: Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
    TextInput {
        id: find
        anchors { fill: parent; leftMargin: 36; rightMargin: 34 } verticalAlignment: TextInput.AlignVCenter; clip: true; focus: true; activeFocusOnTab: true
        color: Theme.ink; font.family: "Geist"; font.pixelSize: 14; selectByMouse: true; selectionColor: "#2168eb"; selectedTextColor: "white"; maximumLength: 80
        Accessible.name: s.hint
        onTextChanged: s.edited(text)
        Keys.onEscapePressed: text = ""
        T { visible: !find.text; text: s.hint; quiet: true; anchors.verticalCenter: parent.verticalCenter }
    }
    Press { visible: find.text !== ""; width: 26; height: 26; label: "Clear the search"; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter } onClicked: { find.text = ""; find.forceActiveFocus() } Glyph { name: "close"; size: 14; anchors.centerIn: parent } }
}
