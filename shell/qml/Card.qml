import QtQuick
import BMC.System
// One group of settings: a quiet title above a sheet with rows.
Column {
    id: c
    property string title
    property string info
    property string find             // more words the search knows it by
    default property alias content: rows.data
    property alias gap: rows.spacing
    width: parent ? parent.width : 0
    spacing: 8
    topPadding: y > 0 ? 24 : 0
    T { visible: c.title; text: c.title; quiet: true; font.weight: Font.Medium; leftPadding: 2; Accessible.role: Accessible.Heading; Accessible.name: c.title }
    Rectangle {
        width: parent.width; height: rows.implicitHeight; radius: Theme.r(12); color: Theme.fill
        border.width: Theme.strong ? 1 : 0; border.color: Theme.ring
        Column { id: rows; x: 18; width: parent.width - 36 }
    }
    T { visible: c.info; text: c.info; quiet: true; font.pixelSize: 13; width: parent.width - 4; leftPadding: 2; wrapMode: Text.WordWrap }
}
