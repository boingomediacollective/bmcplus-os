import QtQuick
import BMC.System
// Somewhere files can be dropped: a folder, or anything with an `act` of its own.
DropArea {
    id: s
    property string to
    property var act            // called with the files' addresses, and whether they come from bmcOS
    property real radius: 10
    property bool quietly: false
    anchors.fill: parent
    keys: ["text/uri-list"]
    onDropped: d => {
        const ours = d.formats.includes("application/x-bmc-files"), files = d.urls
        d.accept(ours ? Qt.MoveAction : Qt.CopyAction)
        s.act ? s.act(files, ours) : Shell.land(files, s.to, ours)
    }
    Rectangle { visible: s.containsDrag && !s.quietly; anchors.fill: parent; radius: s.radius; color: Qt.alpha(Theme.on, .22); border.width: 2; border.color: Theme.on }
}
