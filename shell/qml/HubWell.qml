import QtQuick
import QtQuick.Controls.Basic
// Labelled box to type in, one line or many.
Column {
    id: w
    property string label
    property string info
    property string hint
    property string text
    property int lines: 1
    property int most: 200
    property bool secret: false
    property alias problem: bad.text
    readonly property Item box: loader.item
    signal typed()
    signal accepted()
    width: parent ? parent.width : 300; spacing: 6
    T { text: w.label; visible: text; font.pixelSize: 13; font.weight: Font.Medium }
    component Back: Rectangle { property bool lit; radius: 8; color: Theme.inputFill; border.width: lit ? 2 : 1; border.color: lit ? "#6ea8ff" : Qt.alpha(Theme.inputLine, .55) }
    Loader { id: loader; width: parent.width; sourceComponent: w.lines > 1 ? many : one }
    Component {
        id: one
        TextField {
            text: w.text; onTextEdited: { w.text = text; w.typed() }
            maximumLength: w.most; placeholderText: w.hint; placeholderTextColor: Theme.quiet; echoMode: w.secret ? TextInput.Password : TextInput.Normal
            color: Theme.ink; font.family: "Geist"; font.pixelSize: 15; selectByMouse: true; selectionColor: "#2168eb"; selectedTextColor: "white"
            implicitHeight: 38; leftPadding: 12; rightPadding: 12; onAccepted: w.accepted()
            Accessible.name: w.label || w.hint
            background: Back { lit: parent.activeFocus }
        }
    }
    Component {
        id: many
        TextArea {
            text: w.text; onTextChanged: if (text !== w.text) { if (text.length > w.most) text = text.slice(0, w.most); w.text = text; w.typed() }
            placeholderText: w.hint; placeholderTextColor: Theme.quiet; wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText
            color: Theme.ink; font.family: "Geist"; font.pixelSize: 15; selectByMouse: true; selectionColor: "#2168eb"; selectedTextColor: "white"
            implicitHeight: Math.max(w.lines * 20 + 18, contentHeight + 18); padding: 9; leftPadding: 12; rightPadding: 12
            Accessible.name: w.label || w.hint
            KeyNavigation.priority: KeyNavigation.BeforeItem; KeyNavigation.tab: nextItemInFocusChain(); KeyNavigation.backtab: nextItemInFocusChain(false)
            background: Back { lit: parent.activeFocus }
        }
    }
    T { id: bad; visible: text; color: Theme.error; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap }
    T { visible: text && !bad.text; text: w.info; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap }
}
