import QtQuick
// A question over a window, with Cancel ready.
Rectangle {
    id: q
    property bool shown: false
    property string title
    property string body
    property string yes: "OK"
    signal answered(bool ok)
    anchors.fill: parent; visible: shown; color: Qt.rgba(0, 0, 0, .5); z: 90
    onShownChanged: if (shown) no.forceActiveFocus()
    Keys.onEscapePressed: answered(false)
    MouseArea { anchors.fill: parent; hoverEnabled: true }
    Glass {
        tint: Theme.solid; radius: 16; width: Math.min(380, parent.width - 40); height: c.implicitHeight + 44; anchors.centerIn: parent
        Column {
            id: c
            x: 22; y: 22; width: parent.width - 44; spacing: 8
            T { text: q.title; font.pixelSize: 18; font.weight: Font.DemiBold; width: parent.width; wrapMode: Text.Wrap }
            T { text: q.body; quiet: true; width: parent.width; wrapMode: Text.WordWrap; bottomPadding: 10 }
            Row { spacing: 8; anchors.right: parent.right; Btn { id: no; label: "Cancel"; onClicked: q.answered(false) } Btn { label: q.yes; main: true; onClicked: q.answered(true) } }
        }
    }
}
