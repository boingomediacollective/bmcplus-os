import QtQuick
import BMC.System
// The password of a ZIP, to open one or to make one.
Rectangle {
    id: z
    property bool shown: false
    property bool wrong: false
    property string file
    property var packing: []
    signal answered(string word)
    visible: shown; anchors.fill: parent; color: Qt.rgba(0, 0, 0, .5); z: 30
    onShownChanged: if (shown) { word.text = ""; word.input.forceActiveFocus() } else word.text = ""
    function go() { if (!word.text) return; const w = word.text; shown = false; answered(w) }
    Keys.onEscapePressed: shown = false
    MouseArea { anchors.fill: parent; hoverEnabled: true }
    Glass {
        tint: Theme.solid; radius: 16; width: 400; height: col.implicitHeight + 44; anchors.centerIn: parent
        Column {
            id: col
            x: 22; y: 22; width: parent.width - 44; spacing: 12
            T { text: z.packing.length ? "Choose a password for the ZIP" : "This ZIP needs its password"; font.pixelSize: 18; font.weight: Font.DemiBold }
            T { width: parent.width; wrapMode: Text.WordWrap; quiet: !z.wrong; color: z.wrong ? Theme.error : Theme.quiet; text: z.wrong ? "That password didn’t open it. Try again." : z.packing.length ? "Anyone who opens it has to type this. bmcOS can’t get it back for you, and the names of the files stay readable." : z.file.split("/").pop() }
            Field { id: word; label: "Password"; secret: true; width: parent.width; height: 44; onAccepted: z.go() }
            Row { spacing: 8; anchors.right: parent.right
                Btn { label: "Cancel"; onClicked: z.shown = false }
                Btn { label: z.packing.length ? "Make the ZIP" : "Open"; main: true; enabled: word.text !== ""; onClicked: z.go() } }
        }
    }
}
