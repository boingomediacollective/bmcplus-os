import QtQuick
// A form over a window. Its own buttons go in `buttons`; Escape and Cancel both call `gone`.
Rectangle {
    id: q
    property bool shown: false
    property string title
    property int wide: 420
    property string problem
    default property alias content: body.data
    property alias buttons: foot.data
    signal gone()
    anchors.fill: parent; visible: shown; color: Qt.rgba(0, 0, 0, .5); z: 80
    Shortcut { sequence: "Escape"; enabled: q.shown; onActivated: q.gone() }
    MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
    Glass {
        id: card
        tint: Theme.solid; radius: 16; width: Math.min(q.wide, parent.width - 32); height: Math.min(parent.height - 24, body.implicitHeight + head.height + foot.height + (why.visible ? why.height + 10 : 0) + 72); anchors.centerIn: parent
        T { id: head; x: 22; y: 20; width: parent.width - 44; text: q.title; font.pixelSize: 18; font.weight: Font.DemiBold; elide: Text.ElideRight }
        Flickable {
            id: view
            anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: 10; bottom: why.visible ? why.top : foot.top; bottomMargin: 10 } clip: true
            contentHeight: body.implicitHeight + 8; boundsBehavior: Flickable.StopAtBounds; interactive: contentHeight > height
            Column { id: body; x: 22; y: 4; width: parent.width - 44; spacing: 10 }
        }
        T { id: why; visible: q.problem !== ""; text: q.problem; color: Theme.error; x: 22; width: parent.width - 44; wrapMode: Text.WordWrap; anchors { bottom: foot.top; bottomMargin: 10 } }
        Row { id: foot; spacing: 8; anchors { right: parent.right; rightMargin: 22; bottom: parent.bottom; bottomMargin: 20 } }
    }
}
