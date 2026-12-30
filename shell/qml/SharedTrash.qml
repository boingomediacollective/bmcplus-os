import QtQuick
import BMC.System
// What either founder deleted from the shared drive in the last 30 days.
Item {
    onVisibleChanged: if (visible) Shared.loadTrash()
    T { id: head; x: 16; y: 18; width: parent.width - 32; elide: Text.ElideRight; text: "Things deleted from the shared drive stay here for 30 days."; quiet: true }
    T { visible: Shared.trash.length === 0; text: "The shared trash is empty."; quiet: true; anchors.centerIn: parent }
    ListView {
        anchors { fill: parent; topMargin: 52; leftMargin: 10; rightMargin: 10 } clip: true; model: Shared.trash
        delegate: Item {
            id: b
            required property var modelData
            width: ListView.view.width; height: 52
            FileFace { size: 28; x: 6; kind: b.modelData.folder ? "folder" : "other"; anchors.verticalCenter: parent.verticalCenter }
            Column {
                x: 48; width: parent.width - 250; anchors.verticalCenter: parent.verticalCenter
                T { text: b.modelData.name; width: parent.width; elide: Text.ElideRight }
                T { text: b.modelData.about; quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight }
            }
            T { text: b.modelData.left; quiet: true; font.pixelSize: 13; anchors { right: back.left; rightMargin: 14; verticalCenter: parent.verticalCenter } }
            Btn { id: back; label: "Put back"; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter } onClicked: Shared.putBack(b.modelData.id) }
        }
    }
}
