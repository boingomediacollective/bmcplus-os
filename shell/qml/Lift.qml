import QtQuick
import BMC.System
// Picks files up, so they can be dropped anywhere that takes them. One for each window, because the
// files' own pictures may go away while they are being moved.
Item {
    id: l
    Drag.dragType: Drag.Automatic
    Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
    Drag.proposedAction: Qt.MoveAction
    function start(face, at, paths) {
        if (!paths.length || Drag.active) return
        Drag.mimeData = { "text/uri-list": paths.map(p => Desk.fileUrl(p)).join("\r\n") + "\r\n", "application/x-bmc-files": "1" }
        face.grabToImage(r => { Drag.imageSource = r.url; Drag.hotSpot = at; Drag.active = true })
    }
}
