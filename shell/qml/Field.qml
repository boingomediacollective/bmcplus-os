import QtQuick
FocusScope {
    id: f
    property alias text: input.text
    property alias input: input
    property string label
    property string hint
    property bool secret: false
    property bool numbers: false
    property int big: 17
    property real room: 15           // before the words, for an icon
    signal accepted()
    implicitHeight: 48
    Rectangle {
        anchors.fill: parent; radius: 11; color: Theme.inputFill
        border.width: input.activeFocus ? 2 : 1.5
        border.color: input.activeFocus ? "#6ea8ff" : Theme.inputLine
    }
    TextInput {
        id: input
        anchors { fill: parent; leftMargin: f.room; rightMargin: 15 }
        verticalAlignment: TextInput.AlignVCenter
        focus: true; activeFocusOnTab: true; clip: true; selectByMouse: true
        color: Theme.ink; font.family: Theme.font; font.pixelSize: Math.round(f.big * Theme.text)
        selectionColor: "#2168eb"; selectedTextColor: "white"
        echoMode: f.secret ? TextInput.Password : TextInput.Normal
        inputMethodHints: f.numbers ? Qt.ImhDigitsOnly : f.secret ? Qt.ImhSensitiveData : Qt.ImhNoAutoUppercase
        maximumLength: 128
        onAccepted: f.accepted()
        Accessible.role: Accessible.EditableText
        Accessible.name: f.label
        Accessible.passwordEdit: f.secret
    }
    T { visible: !input.text && f.hint; text: f.hint; quiet: true; font.pixelSize: f.big; x: f.room; width: f.width - f.room - 12; elide: Text.ElideRight; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
}
