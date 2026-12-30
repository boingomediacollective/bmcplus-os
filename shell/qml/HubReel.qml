import QtQuick
import BMC.System
// Reel Book, the screenwriting app at production.bmcplus.tv. It opens in a window of its own, with the same scripts as on the site.
Item {
    property var app
    Column {
        anchors.centerIn: parent; spacing: 8; width: Math.min(460, parent.width - 60)
        Glyph { name: "book"; size: 56; color: Theme.ink; anchors.horizontalCenter: parent.horizontalCenter }
        T { text: "Reel Book"; topPadding: 8; font.pixelSize: 24; font.weight: Font.DemiBold; width: parent.width; horizontalAlignment: Text.AlignHCenter }
        T { text: "Write scripts and plan shots, call sheets and shooting days. It opens in its own window with the same projects as on the site."; quiet: true; font.pixelSize: 15; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; bottomPadding: 10 }
        Btn { label: "Open Reel Book"; main: true; big: true; focus: true; anchors.horizontalCenter: parent.horizontalCenter; onClicked: app.reel() }
        T { text: "The first time, sign in there with your BMC+ account."; quiet: true; font.pixelSize: 13; topPadding: 6; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap }
    }
}
